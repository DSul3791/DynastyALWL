extends SceneTree

const TerrainServerScript := preload("res://scenes/terrain_server/terrain_server.gd")

# Camp defence (Dave 6 Dec 2026, R-NPC-CAMP-LIFE; server_npcs.gd _defend): a goblin near the camp sends the fighters into a line facing it,
# striking it through the strike hook, while the others go to the camp tree; a hurt NPC walks slower and its row carries the hurt bit; no
# blow ever takes an NPC below 1 health.
#   godot --headless --path . --script res://src/worldgen/tools/test_npc_defence.gd

const NpcsScript := preload("res://src/stream/server_npcs.gd")
const NpcCamp := preload("res://src/shared/npc_camp.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _init() -> void:
	var npcs = NpcsScript.new()
	NpcsScript.test_hold_off = true
	var tree: Vector2 = NpcCamp.tree_spot()
	var player: Vector3 = Vector3(tree.x + 10.0, 10.0, tree.y + 10.0)
	npcs.hour_now = func(): return 12.0
	npcs.ground_height = func(_x, _z): return 10.0
	npcs.player_positions = func(): return [player]
	npcs.setup("")
	var d: Dictionary = npcs.cfg["camp_defence"]
	check(not d.is_empty() and (d["fighters"] as Array).has("edda") and (d["hostile"] as Array).has("goblin"), "npcs.json camp_defence lists Edda as a fighter and goblins as hostile")

	for i in 20:
		npcs.tick(0.1)   # all placed at their noon spots

	var foe: Array = [{"id": 7, "sp": "goblin", "pos": Vector3(tree.x - 12.0, 10.0, tree.y)}]
	var blows: Array = []
	npcs.threats = func(_point, _radius): return foe
	npcs.strike = func(id, amount): blows.append([id, amount])
	var marga_from: float = _gap(npcs.npcs["marga"]["pos"], tree)
	var edda: Dictionary = npcs.npcs["edda"]
	var hob: Dictionary = npcs.npcs["hob"]
	var hob_from: float = _gap(hob["pos"], Vector2(foe[0]["pos"].x, foe[0]["pos"].z))
	var waited: int = 0

	# The fighters walk in from where noon finds them. Hob eats at the camp's town table, which moved to the camp's north side on 25 Dec 2026
	# (vendor camp review, about 62 m from the goblin; it was about 50 m): at 1.5 times walk pace he needs about 30 s, so give them up to 60 s,
	# and at least 30 s so the fight itself runs (blows, wounds).
	while waited < 600 and (waited < 300 or not (int(edda["state"]) == NpcsScript.GUARD and int(hob["state"]) == NpcsScript.GUARD)):
		npcs.tick(0.1)
		waited += 1

	check(int(edda["state"]) == NpcsScript.GUARD and int(hob["state"]) == NpcsScript.GUARD, "Edda and Hob stand their ground (%d, %d; Hob came %.1f m in %.1f s)" % [edda["state"], hob["state"], hob_from, waited * 0.1])
	check(_gap(edda["pos"], Vector2(foe[0]["pos"].x, foe[0]["pos"].z)) < 3.0, "Edda is up at the goblin")
	check(absf(_gap(edda["pos"], Vector2(hob["pos"].x, hob["pos"].z)) - float(d["gap_m"])) < 0.6 or _gap(edda["pos"], Vector2(hob["pos"].x, hob["pos"].z)) < 3.0, "side by side with Hob")
	check(blows.size() > 3 and int(blows[0][0]) == 7, "their blows land on the goblin (%d)" % blows.size())
	check(float(edda["hp"]) >= 1.0 and float(edda["hp"]) < float(d["hp"]), "Edda is wounded but alive (%.1f)" % float(edda["hp"]))
	check(_gap(npcs.npcs["marga"]["pos"], tree) < marga_from or _gap(npcs.npcs["marga"]["pos"], tree) < 3.0, "Marga falls back to the camp tree")

	npcs.hit_npc("edda", 1000.0)
	check(is_equal_approx(float(edda["hp"]), 1.0), "no blow takes her below 1 health")
	check(npcs.hurt(edda), "and she is hurt")
	var row: Array = npcs.rows_near(player).filter(func(r): return str(r[0]) == "edda")
	check(row.size() == 1 and (int(row[0][3]) & NpcsScript.HURT_BIT) != 0, "her row carries the hurt bit")
	check(is_equal_approx(npcs._walk_mps(edda), float(npcs.cfg["walk_mps"]) * float(d["hurt_speed"])), "she walks at half speed")

	foe.clear()

	for i in 30:
		npcs.tick(0.1)

	check(not edda.has("raid") and int(edda["state"]) != NpcsScript.GUARD, "the goblin gone, she goes back to her day")

	# A called raid (on_raid, the roving goblin bands' hook): the camp takes up its defence before the band is seen, and strikes nothing.
	var struck: int = blows.size()
	npcs.on_raid(Vector3(tree.x - 50.0, 10.0, tree.y), 1)

	for i in 100:
		npcs.tick(0.1)

	check(bool(edda.get("raid", false)) and _gap(edda["pos"], tree) < 12.0, "a called raid: Edda stands in the line by the camp tree (%.1f m)" % _gap(edda["pos"], tree))
	check(blows.size() == struck, "and strikes at nothing yet")
	# The real threat rule (terrain_server npc_threat, animal audit 2-1): a companion, a stray or orphan pup and a bandit who gave up are spared.
	var fake := FakeAnimals.new()
	fake.companions = FakeCompanions.new()
	var picks: Array = []

	for a in [{"sp": "wolf"}, {"sp": "wolf", "companion_id": "k1"}, {"sp": "wolf", "orphan": true}, {"sp": "bandit", "gave_up": true}, {"sp": "bandit"}]:
		picks.append(TerrainServerScript.npc_threat(fake, a))

	check(picks == [true, false, false, false, true], "fighters strike a wild wolf and a fighting bandit, never a companion, an orphan pup or a bandit who gave up (%s)" % str(picks))
	print("npc defence: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _gap(pos: Vector3, to: Vector2) -> float:
	return Vector2(pos.x - to.x, pos.z - to.y).length()


class FakeCompanions:
	func handles(a: Dictionary) -> bool:
		return a.has("companion_id") or a.has("stray_for") or a.has("orphan")


class FakeAnimals:
	var companions = null

	func may_attack(_a: Dictionary) -> bool:
		return true
