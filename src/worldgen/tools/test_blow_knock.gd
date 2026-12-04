extends SceneTree

# A blow felt (R-COMBAT-HIT-FELT, Dave 3 Dec 2026: "knock players down knock them backwards make sounds"). No models:
#   1. sizes from data/animals/knock.json: a moose, elk, bear or boar is big, a wolf pack or lynx medium, a fox small;
#   2. a big blow pushes the player 1.6 m straight away from the attacker and knocks them down; a medium one staggers them back with no
#      knockdown; a small one only nips (no push), and every one is still sent to the victim (its side for the red pulse);
#   3. no stun-lock: no new push or knockdown while down or for safe_s after; one comes again once that has passed;
#   4. the push stops short of a wall or structure (the real log wall, structure_blocks_step), deep water, a bank and a drop;
#   5. through server_items.hurt_player as the server scene wires it: a moose blow lies the player down (stance 3, the strain stance's body
#      bit 16, drawn lying to the others) over the stance they chose, which is kept: animals see it unchanged (wolf_info), it cannot be
#      changed while down, and after down_s the strain stance is the chosen one again with no one standing them up; no knock
#      while swimming.
#   godot --headless --path . --script res://src/worldgen/tools/test_blow_knock.gd

const KnockScript := preload("res://src/stream/server_knock.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const DIR := "user://test_blow_knock"

var failures: int = 0
var clock: int = 100000
var sent: Array = []


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failures += 0 if ok else 1


func make() -> Object:
	var k = KnockScript.new()
	k.now_ms = func() -> int: return clock
	k.send = func(peer, from, push, down_ms): sent.append([peer, from, push, down_ms])
	return k


func _init() -> void:
	_sizes()
	_pushes()
	_no_lock()
	_stops()
	_server()
	print("test_blow_knock: %s" % ("PASS" if failures == 0 else "%d FAILED" % failures))
	quit(1 if failures > 0 else 0)


func _sizes() -> void:
	var k = make()

	for sp in ["moose", "elk", "bear", "black_bear", "boar"]:
		check(k.size_of(sp) == "big", "%s is big" % sp)

	for sp in ["wolves", "lynx", "bandit", "goblin"]:
		check(k.size_of(sp) == "medium", "%s is medium" % sp)

	check(k.size_of("fox") == "small" and k.size_of("mink") == "small", "a fox and a mink are small (the default)")
	var big: Dictionary = k.row_of("moose")
	check(float(big.get("push_m", 0.0)) > float(k.row_of("wolves").get("push_m", 0.0)) and float(k.row_of("fox").get("push_m", 1.0)) == 0.0, "push: big over medium, small none")
	check(float(big.get("down_s", 0.0)) > 0.0 and float(k.row_of("wolves").get("down_s", 1.0)) == 0.0, "only big knocks down")


func _pushes() -> void:
	var at: Vector3 = Vector3(10.0, 0.9, 0.0)
	var k = make()
	sent.clear()
	var r: Dictionary = k.blow(1, "moose", Vector3(8.0, 0.9, 0.0), at)
	var push: Vector3 = r["push"]
	check(absf(push.length() - 1.6) < 0.01 and push.normalized().dot(Vector3(1.0, 0.0, 0.0)) > 0.999 and push.y == 0.0, "a moose pushes 1.6 m straight away, flat (%s)" % str(push))
	check(float(r["down_s"]) > 1.0 and k.down(1), "a moose knocks the player down")
	check(sent.size() == 1 and int(sent[0][3]) == int(float(r["down_s"]) * 1000.0) and (sent[0][1] as Vector3) == Vector3(8.0, 0.9, 0.0), "the victim is told the push, the knockdown and where the blow came from")

	r = k.blow(2, "wolves", Vector3(10.0, 0.9, 2.0), at)
	push = r["push"]
	check(absf(push.length() - 0.7) < 0.01 and push.z < -0.69 and float(r["down_s"]) == 0.0 and not k.down(2), "a wolf staggers the player 0.7 m back, no knockdown")

	sent.clear()
	r = k.blow(3, "fox", Vector3(9.0, 0.9, 0.0), at)
	check((r["push"] as Vector3) == Vector3.ZERO and float(r["down_s"]) == 0.0 and sent.size() == 1, "a fox only nips, and the nip is still sent (its side)")

	r = k.blow(4, "moose", Vector3(8.0, 0.9, 0.0), at, false)
	check((r["push"] as Vector3) == Vector3.ZERO and not k.down(4), "not free (swimming, a ladder): no push, no knockdown")


func _no_lock() -> void:
	var at: Vector3 = Vector3(0.0, 0.9, 0.0)
	var from: Vector3 = Vector3(-2.0, 0.9, 0.0)
	var k = make()
	k.blow(1, "moose", from, at)
	var down_ms: int = int(float(k.row_of("moose")["down_s"]) * 1000.0)
	var safe_ms: int = int(float(k.cfg.get("safe_s", 3.0)) * 1000.0)
	clock += 500
	var r: Dictionary = k.blow(1, "moose", from, at)
	check((r["push"] as Vector3) == Vector3.ZERO and float(r["down_s"]) == 0.0, "a second blow while down: no new push or knockdown")
	check(k.down(1), "still down at 0.5 s")
	clock += down_ms
	check(not k.down(1), "up after down_s, by the clock alone")
	clock += safe_ms - 600
	r = k.blow(1, "moose", from, at)
	check((r["push"] as Vector3) == Vector3.ZERO and not k.down(1), "inside the safe time after getting up: no knockdown")
	clock += 700
	r = k.blow(1, "moose", from, at)
	check((r["push"] as Vector3).length() > 1.5 and k.down(1), "after the safe time a big blow knocks down again")
	clock += 100000


func _stops() -> void:
	var at: Vector3 = Vector3(0.0, 0.9, 0.0)
	var from: Vector3 = Vector3(-2.0, 0.9, 0.0)
	var k = make()
	k.blocked = func(_a: Vector3, b: Vector3) -> bool: return b.x > 0.6
	check(absf((k.path(from, at, 1.6)).length() - 0.5) < 0.01, "a wall at 0.6 m: the push stops at 0.5 m")
	k.blocked = Callable()
	k.water_depth_at = func(p: Vector3) -> float: return 1.5 if p.x > 1.05 else 0.3
	check(absf(k.path(from, at, 1.6).length() - 1.0) < 0.01, "deep water past 1 m: the push stops at its edge")
	k.water_depth_at = Callable()
	k.ground_height = func(x: float, _z: float) -> float: return 0.0 if x < 0.8 else 1.0
	check(absf(k.path(from, at, 1.6).length() - 0.75) < 0.01, "a 1 m bank: the push stops below it")
	k.ground_height = func(x: float, _z: float) -> float: return 0.0 if x < 0.3 else -3.0
	check(absf(k.path(from, at, 1.6).length() - 0.25) < 0.01, "a 3 m drop: the push stops at the edge")
	k.ground_height = func(_x: float, _z: float) -> float: return 0.0
	check(k.path(at, at, 1.0).length() > 0.99, "an attacker right on the player still pushes them somewhere")

	# The real log wall (structure_blocks_step), as the server scene wires blow_blocked.
	var items = _items("knockwall0001")
	var wall: int = items.dev_place("log_wall@1.0,0.0,90")
	k.ground_height = func(_x: float, _z: float) -> float: return 10.0
	k.blocked = func(a: Vector3, b: Vector3) -> bool: return items.structure_blocks_step(a.x, a.z, b.x, b.z, 0.0)
	var got: float = k.path(Vector3(-2.0, 10.9, 0.0), Vector3(0.0, 10.9, 0.0), 1.6).length()
	check(wall != 0 and got >= 0.5 and got < 1.0, "a log wall 1 m behind: pushed up to it, never through it (%.2f m)" % got)
	items._finish_writer()


func _items(key: String):
	DirAccess.make_dir_recursive_absolute(DIR)

	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.send_vitals = func(_p, _h, _he, _w, _t, _l, _f): pass
	items.send_notice = func(_p, _t): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(ItemTableScript.load_default(), DIR)
	items.peer_connected_hello(1, key)
	items.report_position(1, Vector3(0.0, 10.9, 0.0))
	return items


func _server() -> void:
	var items = _items("knockserver0001")
	items.knock.now_ms = func() -> int: return clock
	var told: Array = []
	items.knock.send = func(peer, from, push, down_ms): told.append([peer, from, push, down_ms])
	var strain: Array = []
	items.send_strain = func(_p, _s, _st, _f, stance): strain.append(stance)
	var r: String = items.hurt_player(1, 10.0, false, "moose", 10.0, "", 0.0, Vector3(-2.0, 10.9, 0.0))
	check(r == "hurt" and told.size() == 1 and (told[0][2] as Vector3).length() > 1.5 and int(told[0][3]) > 0, "a moose blow through hurt_player is told to the victim with its push and knockdown")
	items._stance[1] = 1   # crouched when struck
	check(items.knocked_down(1) and items.stance_of(1) == 1 and int(items.wolf_info()[0]["stance"]) == 1, "knocked down (the others draw them lying); the chosen stance underneath is kept, as the animals see it")
	items._strain_tick(1, 0.25)
	check(not strain.is_empty() and (int(strain.back()) & 16) != 0 and (int(strain.back()) & 3) == 3, "the strain stance says lying with the body out of the player's hands")
	items._set_stance(1, 0)
	check(items.stance_of(1) == 1, "no stance change by choice while down")
	items.report_position(1, Vector3(0.5, 10.9, 0.0), Vector3(5.0, 0.0, 0.0))   # the push, reported at its 5 m/s
	OS.delay_msec(60)
	items.report_position(1, Vector3(0.8, 10.9, 0.0), Vector3(5.0, 0.0, 0.0))
	check(items.knocked_down(1) and items.stance_of(1) == 1 and not items.crawling_of(1), "the push's speed changes no stance and is no crawl")
	clock += 1300
	items._strain_tick(1, 0.25)
	check(not items.knocked_down(1) and (int(strain.back()) & 16) == 0 and (int(strain.back()) & 3) == 1, "after down_s the strain stance is the chosen one again (crouched), the body back in their hands")
	items._stance[1] = 0
	check(items.vitals_of(1)["health"] < 100.0, "the damage itself still lands")

	clock += 100000
	told.clear()
	items.set_swimming(1, true)
	items.hurt_player(1, 10.0, false, "moose", 10.0, "", 0.0, Vector3(-2.0, 10.9, 0.0))
	check(told.size() == 1 and (told[0][2] as Vector3) == Vector3.ZERO and not items.knocked_down(1), "swimming: the blow is told (its side) but no push or knockdown")
	items.set_swimming(1, false)

	told.clear()
	items.hurt_player(1, 10.0, false, "moose", 10.0)
	check(told.is_empty(), "a blow with no known origin is not a knock")
	items._finish_writer()
