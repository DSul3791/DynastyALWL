extends SceneTree

# Classic NPCs step A (Radar, 2026-10-21): schedules, markers and slots, dormant NPCs, the shared steering, the admin key check
# and what 60 NPCs cost.
#   godot --headless --path . --script res://src/worldgen/tools/test_npcs.gd

const TimingScale := preload("res://src/worldgen/tools/timing_scale.gd")
const NpcsScript := preload("res://src/stream/server_npcs.gd")
const AdminScript := preload("res://src/stream/server_admin.gd")
const Steering := preload("res://src/shared/steering.gd")

var failures: int = 0
var hour: float = 3.5
var players: Array = [Vector3(58401.0, 10.0, 71342.0)]   # by Edda and Hob's camp: 15 m from the camp fire (camp.json fire; the ring moved 21 Dec 2026, #2741, and 25 Dec 2026 by (+8, +104))
var wall: Array = []   # [x, z, radius] circles nothing may enter


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func make(dir: String):
	var npcs = NpcsScript.new()
	NpcsScript.test_hold_off = true
	npcs.hour_now = func(): return hour
	npcs.ground_height = func(_x, _z): return 10.0
	npcs.blocked = func(x, z):
		for w in wall:
			if Vector2(x - w[0], z - w[1]).length() < w[2]:
				return true
		return false
	npcs.player_positions = func(): return players
	npcs.setup(dir)
	return npcs


func rep(name: String, n: int) -> Array:
	var out: Array = []

	for i in n:
		out.append(name)

	return out


func run(npcs, seconds: float, step: float = 0.1) -> void:
	var t: float = 0.0

	while t < seconds:
		npcs.tick(step)
		t += step


func _init() -> void:
	var dir: String = "user://test_npcs"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var npcs = make(dir)
	var town: Array = npcs.npcs.keys().filter(func(id): return str(npcs.npcs[id].get("tribe", "")) == "")   # the goblin tribes' members are test_goblin_camp's
	var cast: int = (npcs.cfg["npcs"] as Array).size()   # Hob, Edda and the caravan's trainers (R-SKILLS-TRAINERS)
	check(town.size() == cast and town.has("hob") and town.has("edda") and npcs.markers.size() >= 6, "the data loads: the camp's people and the markers (%s)" % str(town))
	check(npcs.roster().filter(func(row): return not str(row[3]).begins_with("goblin:")).size() == cast, "the roster lists them all")

	# A player arrives at night: the shopkeeper is asleep in his wagon (R-NPC-CAMP-WAGONS), the guard keeps watch, both placed by the schedule.
	run(npcs, 0.2)
	var hob: Dictionary = npcs.npcs["hob"]
	var edda: Dictionary = npcs.npcs["edda"]
	check(hob["placed"] and int(hob["state"]) == npcs.SLEEP and str(hob["package"]) == "sleep", "3:30 the shopkeeper sleeps (%s)" % str(hob["package"]))
	check(edda["placed"] and int(edda["state"]) == npcs.SIT and str(edda["package"]) == "watch", "3:30 the guard keeps watch from her chair (%s)" % str(edda["package"]))
	check(bool(hob.get("inside", false)) and str(hob["claims"].get("bed", "")) == "", "the shopkeeper sleeps inside his wagon, no bed on the ground")
	var sent: Array = npcs.rows_near(players[0]).map(func(row): return str(row[0]))
	check(sent.has("edda") and not sent.has("hob"), "the guard is sent to a player nearby; Hob, in his wagon, is not (%s)" % str(sent))

	# Morning: Hob gets up and walks to his post (work at 7); it takes about distance / 1.4 seconds.
	hour = 7.5
	var bed: Vector3 = hob["pos"]
	var post_id: String = ""
	run(npcs, 0.5)
	post_id = str(hob["claims"].get("post", ""))
	check(post_id != "" and int(hob["state"]) == npcs.WALK, "7:30 he is walking to a post (%s)" % post_id)
	var dist: float = Vector2(npcs.markers[post_id]["x"] - bed.x, npcs.markers[post_id]["z"] - bed.z).length()
	run(npcs, dist / 1.4 + 3.0)
	check(int(hob["state"]) == npcs.STAND and Vector2(hob["pos"].x - npcs.markers[post_id]["x"], hob["pos"].z - npcs.markers[post_id]["z"]).length() < 0.6, "and he arrives and stands there")
	check(not npcs.markers[str(hob["claims"].get("post", ""))]["users"].is_empty() and str(hob["claims"].get("bed", "")) == "", "his bed is let go")

	# Two NPCs never share one chair: with three sitters and two chairs the third has none.
	var crowd = make(dir)

	for n in 3:
		crowd._add_npc({"id": "sitter%d" % n, "name": "S", "schedule": rep("sit", 24)}, Vector3.INF)

	hour = 12.5
	run(crowd, 0.5)
	var used: Dictionary = {}

	for id in ["sitter0", "sitter1", "sitter2"]:
		var c: String = str(crowd.npcs[id]["claims"].get("chair", ""))

		if c != "":
			check(not used.has(c), "chair %s is held by one NPC only" % c)
			used[c] = true

	check(used.size() <= 2, "only two chairs, so at most two sitters hold one (%d)" % used.size())

	# A raid at night brings a sleeper out of its wagon, seen (R-NPC-CAMP-WAGONS).
	var night = make(dir)
	var hour_was: float = hour
	hour = 3.5
	run(night, 0.2)
	check(bool(night.npcs["hob"].get("inside", false)), "at night Hob is in his wagon")
	night.on_raid(night.npcs["hob"]["pos"] + Vector3(20.0, 0.0, 0.0))
	run(night, 0.3)
	check(not bool(night.npcs["hob"].get("inside", false)), "a raid brings him out of his wagon")
	check(night.rows_near(players[0]).any(func(row): return str(row[0]) == "hob"), "out for a raid, he is seen")
	hour = hour_was

	# Far from everyone an NPC is dormant: not stepped at all, and placed from the schedule when a player comes.
	var far = make(dir)
	players = [Vector3(0.0, 10.0, 0.0)]
	hour = 12.5
	run(far, 2.0)
	check(far.ticks_run == 0 and far.rows_near(Vector3(0.0, 10.0, 0.0)).is_empty(), "no player within 200 m: nothing is simulated or sent")
	players = [Vector3(58401.0, 10.0, 71342.0)]
	run(far, 0.2)
	check(far.npcs["hob"]["placed"] and int(far.npcs["hob"]["state"]) == far.SIT, "a player arrives at 12:30 and Hob is already in his chair")

	# The shared steering walks around something in the way and still arrives.
	var ground: Callable = func(_x, _z): return 10.0
	var block: Callable = func(x, z): return Vector2(x - 5.0, z).length() < 2.0
	var at: Vector3 = Vector3(0.0, 10.0, 0.0)
	var goal: Vector3 = Vector3(10.0, 10.0, 0.0)
	var heading: float = 0.0
	var steps: int = 0
	var entered: bool = false

	while steps < 400:
		var r: Dictionary = Steering.step(at, goal, 1.4, 0.1, ground, block, 0.4, heading)

		if r["arrived"]:
			break

		at = r["pos"]
		heading = r["heading"]
		entered = entered or Vector2(at.x - 5.0, at.z).length() < 2.0
		steps += 1

	check(steps < 400 and not entered, "steering sidesteps a pond in the way and arrives (%d steps)" % steps)
	var steep: Callable = func(x, _z): return 10.0 + maxf(x - 3.0, 0.0) * 5.0
	var wall_r: Dictionary = Steering.step(Vector3(3.0, 10.0, 0.0), Vector3(10.0, 10.0, 0.0), 1.4, 0.1, steep, Callable(), 0.4, 0.0)
	check(not wall_r["moved"] or wall_r["heading"] != 0.0, "a cliff straight ahead is not walked up")

	# Admin keys: nobody without data/admin.json.
	var admin = AdminScript.new()
	admin.enforce = true
	admin.load_keys(["user://nope/admin.json"])
	check(AdminScript.new().is_admin("anything") or AdminScript.check_enabled(), "with the check off everybody is an admin")
	var ident = load("res://src/stream/identity_provider.gd").new()
	var acct: String = ident.authenticate(1, "key-one")
	check(acct == "local:key-one" and ident.store_key(acct) == "key-one" and ident.store_key("google:abc") == "" and ident.authenticate(1, "") == "", "the local identity maps a key to local:<key> and back")
	check(not admin.is_admin("anything") and not admin.is_admin("") and admin.count() == 0, "no admin file means no admins")
	var f: FileAccess = FileAccess.open(dir + "/admin.json", FileAccess.WRITE)
	f.store_string("{\"keys\": [\"key-one\"]}")
	f.close()
	admin.load_keys([dir + "/admin.json"])
	check(admin.is_admin("key-one") and admin.is_admin("local:key-one") and not admin.is_admin("key-two"), "only listed keys are admins, as raw keys or account ids")
	check(not FileAccess.get_file_as_string("res://data/admin.example.json").contains("\"keys\": []") , "the example file shows the shape")

	# Admin additions survive a restart; two NPCs still never share.
	var placed = make(dir)
	var marker_id: String = placed.add_marker("chair", 1.0, 2.0, 90.0)
	check(placed.place_npc("hob", 53340.0, 68490.0) and not placed.place_npc("nobody", 0.0, 0.0), "admin can move a known NPC")
	var again = make(dir)
	check(again.markers.has(marker_id) and again.npcs["hob"]["home"].x == 53340.0, "admin markers and homes are saved")

	# G12 boat trade: Corwin keeps to his own landing across the sea: his post in trade hours, his bed at night; the town point ignores it.
	var players_was: Array = players
	players = [Vector3(61290.0, 10.0, 66450.0)]
	var port = make(dir)
	hour = 12.5
	run(port, 0.5)
	check(str(port.npcs["corwin"]["claims"].get("post", "")) == "post_corwin", "12:30 Corwin holds his own post at the landing (%s)" % str(port.npcs["corwin"]["claims"]))
	hour = 23.5
	run(port, 0.5)
	check(str(port.npcs["corwin"]["claims"].get("bed", "")) == "bed_corwin", "23:30 he holds his own bed there (%s)" % str(port.npcs["corwin"]["claims"]))
	check(port.town_point().distance_to(Vector2(61280.0, 66448.0)) > 1000.0, "the town point stays at the camp, not the port (%s)" % str(port.town_point()))
	players = players_was

	# G15 slice 2: Odran the pedlar is away (not drawn) but on his visit; then at his post in the camp ring.
	var here: Array = [false]
	var cart = make(dir)
	cart.visiting = func(id): return id == "odran" and here[0]
	players = [Vector3(58408.0, 10.0, 71344.0)]
	hour = 9.0
	cart.tick(0.01)
	check(bool(cart.npcs["odran"].get("away", false)) and not cart.rows_near(Vector3(58408.0, 10.0, 71344.0)).any(func(r): return str(r[0]) == "odran"), "off his day: away from the first tick (activation)")
	run(cart, 0.5)
	check(bool(cart.npcs["odran"].get("away", false)) and not cart.rows_near(Vector3(58408.0, 10.0, 71344.0)).any(func(r): return str(r[0]) == "odran"), "off his day: away, not sent")
	here[0] = true
	run(cart, 0.5)
	var odran_at: Vector3 = cart.npcs["odran"]["pos"]
	check(not bool(cart.npcs["odran"].get("away", false)) and Vector2(odran_at.x - 58408.0, odran_at.z - 71341.0).length() < 1.0 and cart.rows_near(Vector3(58408.0, 10.0, 71344.0)).any(func(r): return str(r[0]) == "odran"), "his day: at his post in the camp ring, sent (%s)" % str(odran_at))
	here[0] = false
	run(cart, 0.5)
	check(bool(cart.npcs["odran"].get("away", false)), "after dusk: away again")
	var lone = make(dir)
	run(lone, 0.5)
	check(bool(lone.npcs["odran"].get("away", false)), "no visiting hook: he never comes")
	players = players_was

	# Cost: 60 NPCs, all near and walking.
	var big = make(dir)
	for n in 58:
		big._add_npc({"id": "n%d" % n, "name": "N", "schedule": rep("work", 12) + rep("sit", 12)}, Vector3(58430.0 + float(n % 10), 0.0, 71335.0 + float(n / 10)))

	hour = 11.5
	run(big, 1.0)
	hour = 12.5
	var t0: int = Time.get_ticks_usec()
	var ticks: int = 600

	for n in ticks:
		big.tick(0.1)

	var per: float = float(Time.get_ticks_usec() - t0) / float(ticks) / 1000.0
	print("npc cost: %d NPCs, %.3f ms per 10 Hz tick, %d steps taken" % [big.npcs.size(), per, big.ticks_run])
	check(per < 1.2 * TimingScale.scale(), "60 NPCs cost under 1.2 ms a tick (%.3f; limit scaled by machine load %.2f)" % [per, TimingScale.scale()])   # 1.2 ms (coordinator 19 Dec 2026): Lane A measured 1.094 ms avg on NPCs_Useful_Branch 91895b81 in every round

	print("npc tests: %d failures" % failures)
	quit(1 if failures > 0 else 0)
