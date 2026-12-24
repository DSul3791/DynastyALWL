extends SceneTree

# Classic NPC talk, step B: validates every dialogue file (reachable nodes, valid effects and conditions, short sentences, a
# complaint pool of eight for the unwell fallback) and plays Hob's quest through the server.
#   godot --headless --path . --script res://src/worldgen/tools/test_dialogue.gd

const ItemTableScript := preload("res://src/shared/item_table.gd")
const ItemsScript := preload("res://src/stream/server_items.gd")
const NpcsScript := preload("res://src/stream/server_npcs.gd")
const DialogueScript := preload("res://src/stream/server_dialogue.gd")
const SkillWebScript := preload("res://src/shared/skill_web.gd")
const StaticProvider := preload("res://src/stream/static_provider.gd")
const Net := preload("res://src/stream/terrain_net.gd")
const Trainers := preload("res://src/shared/trainers.gd")

const COND_KEYS := ["flag", "flag_not", "hour_between", "has_item", "can_train", "not_ready", "trainer", "min_rep", "rank", "napping", "admin"]
const EFFECT_KEYS := ["set_flag", "clear_flag", "give_item", "take_item", "train_skill", "add_rep", "open_shop", "wanted_order", "bandit_camp", "goblin_camp", "night_watch", "thief_reward", "named_beast", "beast_sell", "ruin_place", "ghost_met", "ghost_lead", "records"]
const BARKS := ["greeting", "farewell", "idle", "complaint", "cooldown"]

var failures: int = 0
var said: Array = []
var hour: float = 12.5


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func words_ok(text: String) -> bool:
	for sentence in text.replace("!", ".").replace("?", ".").split("."):
		if sentence.strip_edges().split(" ", false).size() > 14:
			return false

	return true


func validate(table) -> void:
	var provider = StaticProvider.new()
	provider.load_dir()
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/npcs.json"))

	var bad: Array = Trainers.problems(Trainers.load_cfg(), JSON.parse_string(FileAccess.get_file_as_string("res://data/items/skills.json")))
	check(bad.is_empty(), "trainers.json fits skills.json: each taught skill in one type, no general skill taught, no lesson lifting another type's skill (%s)" % str(bad))
	check(Trainers.by_npc(Trainers.load_cfg()).get("edda", {}).get("title", "") == "Weapons Trainer" and Trainers.by_npc(Trainers.load_cfg()).get("hob", {}).get("title", "") == "Craftsman", "Edda is the Weapons Trainer and Hob the Craftsman (Dave 5 Dec 2026)")

	for npc_id in provider.trainers:
		var asks: Dictionary = {}

		for node in provider.trees.get(npc_id, {}).get("nodes", {}).values():
			for ch in node.get("choices", []):
				if ch.get("if", {}).has("trainer"):
					asks[str(ch["if"]["trainer"]) + ">" + str(ch.get("goto", ""))] = true

		check(provider.trees[npc_id]["nodes"]["lessons"]["choices"].size() <= 9, "%s's lessons fit the talk panel's 9 answers (a type of 9 skills hides Never mind)" % npc_id)
		check(asks.has("ready>lessons") and asks.has("not_ready>not_ready") and str(provider.trees[npc_id]["nodes"].get("not_ready", {}).get("text", "")).begins_with("You are not ready yet."), "%s asks for its lessons and says not ready yet before 24 (%s)" % [npc_id, str(asks.keys())])

	var beasts: Array = []   # the dragons that talk (R-CREATURE-DRAGON-TALK): their files are checked like a person's

	for row in (JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/animals.json"))["species"] as Dictionary).values():
		if row.has("talker"):
			beasts.append({"id": row["talker"]["id"], "voice": row["talker"].get("voice", row["talker"]["id"])})

	for npc in cfg["npcs"] + beasts:
		var id: String = str(npc["id"])
		check(provider.has_npc(id), "%s has a dialogue file" % id)
		var voices: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/voices.json")).get("voices", {})
		check(voices.has(str(npc.get("voice", id))), "%s has a text to voice entry in voices.json" % id)

		if provider.has_npc(id) and provider.trees[id].has("voice"):
			check(voices.has(str(provider.trees[id]["voice"])), "%s dialogue voice has an entry in voices.json" % id)

		if not provider.has_npc(id):
			continue

		var tree: Dictionary = provider.trees[id]

		for kind in BARKS:
			check(not tree.get("barks", {}).get(kind, []).is_empty(), "%s has %s barks" % [id, kind])
			for line in tree.get("barks", {}).get(kind, []):
				check(words_ok(str(line)) and str(line).length() <= 100, "%s bark short enough: %s" % [id, line])

		check(tree.get("barks", {}).get("complaint", []).size() >= 8, "%s has a complaint pool of eight or more" % id)
		var nodes: Dictionary = tree.get("nodes", {})
		var seen: Dictionary = {}
		var queue: Array = []

		for root_row in tree.get("roots", []):
			check(nodes.has(str(root_row.get("node", ""))), "%s root node exists" % id)
			queue.append(str(root_row.get("node", "")))

			for key in root_row.get("if", {}):
				check(COND_KEYS.has(key), "%s root condition %s is known" % [id, key])

		while not queue.is_empty():
			var node_id: String = queue.pop_back()

			if seen.has(node_id) or not nodes.has(node_id):
				continue

			seen[node_id] = true

			for c in nodes[node_id].get("choices", []):
				var go: String = str(c.get("goto", "end"))
				check(go == "end" or nodes.has(go), "%s.%s goes to a real node (%s)" % [id, node_id, go])
				queue.append(go)

				for key in c.get("if", {}):
					check(COND_KEYS.has(key), "%s.%s condition %s is known" % [id, node_id, key])

		for node_id in nodes:
			var node: Dictionary = nodes[node_id]
			check(seen.has(node_id), "%s.%s is reachable" % [id, node_id])
			check(bool(node.get("end", false)) or not node.get("choices", []).is_empty(), "%s.%s is not a dead end" % [id, node_id])
			var raw: Variant = node.get("text", "")

			for line in (raw if typeof(raw) == TYPE_ARRAY else [raw]):
				check(str(line).begins_with("$") or (words_ok(str(line)) and str(line).length() <= 140), "%s.%s line short enough" % [id, node_id])

			for e in node.get("effects", []):
				var known: bool = false

				for k in EFFECT_KEYS:
					known = known or e.has(k)

				check(known, "%s.%s effect is known" % [id, node_id])

				for k in ["give_item", "take_item"]:
					if e.has(k):
						check(table.number_of(str(e[k][0])) > 0 and int(e[k][1]) >= 1 and int(e[k][1]) <= 5, "%s.%s %s is a real item, 1 to 5" % [id, node_id, k])


func _init() -> void:
	var table = ItemTableScript.load_default()
	validate(table)

	var dir: String = "user://test_dialogue"
	DirAccess.make_dir_recursive_absolute(dir)

	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)

	var items = ItemsScript.new()
	items.send_full = func(_p, _b): pass
	items.send_slots = func(_p, _b): pass
	items.send_world_items = func(_p, _a, _r): pass
	items.ground_height = func(_x, _z): return 10.0
	items.setup(table, dir)
	items.peer_connected_hello(1, "talk-key-000001")
	var npcs = NpcsScript.new()
	NpcsScript.test_hold_off = true
	npcs.hour_now = func(): return hour
	npcs.ground_height = func(_x, _z): return 10.0
	npcs.player_positions = func(): return items.peer_positions()
	npcs.setup(dir)
	var talk = DialogueScript.new()
	talk.items = items
	talk.npcs = npcs
	talk.hour_now = func(): return hour
	talk.send_say = func(peer, id, npc_name, text, voice, choices, ends): said.append({"peer": peer, "id": id, "name": npc_name, "text": text, "voice": voice, "choices": choices, "ends": ends})
	talk.setup(dir)

	# Far from everyone nothing is placed; the player walks up to Hob's chair at 12:30.
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	npcs.tick(0.2)
	talk.talk(1, "hob", -1)
	check(said.is_empty(), "too far from the NPC: no answer")
	items.report_position(1, Vector3(npcs.markers["chair_1"]["x"] + 1.0, 10.0, npcs.markers["chair_1"]["z"]))
	npcs.tick(0.2)
	npcs.tick(0.2)
	check(npcs.npcs["hob"]["placed"], "Hob is placed once the player is near")
	talk.talk(1, "nobody", -1)
	check(said.is_empty(), "an unknown NPC gets no answer")
	var talk_t0: int = Time.get_ticks_msec()
	talk.talk(1, "hob", -1)
	check(said.size() == 1 and str(said[0]["text"]).contains("Hob") and said[0]["choices"].size() == 3 and not said[0]["ends"], "the first talk introduces Hob with three choices")
	check(talk.flags_of("talk-key-000001", "hob").has("met"), "meeting him sets the flag")
	check(int(talk._last_msec.get(1, -1)) >= talk_t0, "the first request starts the pace")
	talk._last_msec[1] = Time.get_ticks_msec()   # pin the clock: no time has passed since it (a loaded test PC can take longer than the pace between two lines)
	talk.talk(1, "hob", 0)
	check(said.size() == 1, "a second request inside a quarter second is ignored")
	talk._last_msec.clear()
	talk.talk(1, "hob", 2)
	check(said.size() == 2 and bool(said[1]["ends"]) and str(said[1]["text"]) != "", "Goodbye ends with a farewell bark")

	# Second visit: the shorter greeting and the quest choices.
	talk._last_msec.clear()
	talk.talk(1, "hob", -1)
	var again: Dictionary = said.back()
	check(again["choices"].size() == 7 and str(again["choices"][2]).contains("help") and str(again["choices"][3]) == "Teach me a craft." and str(again["choices"][4]).contains("order") and str(again["choices"][5]).contains("thieves"), "a known visitor is offered the quest, the lesson (answered with not ready yet), the order of the day and the thieves (%s)" % str(again["choices"]))
	talk._last_msec.clear()
	talk.talk(1, "hob", 2)
	check(talk.flags_of("talk-key-000001", "hob").has("quest_firewood"), "taking the quest sets its flag")
	talk._last_msec.clear()
	talk.talk(1, "hob", 0)   # I will.
	talk._last_msec.clear()
	talk.talk(1, "hob", -1)
	var texts: Array = []

	for choice in said.back()["choices"]:
		texts.append(str(choice))

	check(texts.has("About the firewood...") and not texts.has("I have your firewood.") and not texts.has("Can I help with anything?"), "with the quest open and no wood he only reminds you (%s)" % str(texts))
	talk._last_msec.clear()
	talk.talk(1, "hob", texts.find("About the firewood..."))
	check(not str(said.back()["choices"]).contains("I have your firewood."), "the reminder offers no handing-over without the wood")
	talk._last_msec.clear()
	talk.talk(1, "hob", said.back()["choices"].size() - 1)   # On my way.

	# Hand over the wood: under "About the firewood..." (Hob shows at most 9 answers at once, coordinator 30 Nov 2026).
	items.action(1, Net.ACT_ADMIN_GIVE, table.number_of("firewood"), 0, 3, Vector3.ZERO)
	talk._last_msec.clear()
	talk.talk(1, "hob", -1)
	var top: Array = Array(said.back()["choices"]).map(func(t): return str(t))   # the choices come as a PackedStringArray
	check(not top.has("I have your firewood.") and top.size() <= 9, "the handing-over is not a top answer (%s)" % str(top))
	talk._last_msec.clear()
	talk.talk(1, "hob", top.find("About the firewood..."))
	var idx: int = -1
	var c: Array = said.back()["choices"]

	for i in c.size():
		if str(c[i]) == "I have your firewood.":
			idx = i

	check(idx >= 0, "with three firewood the handing-over choice appears under About the firewood")
	talk._last_msec.clear()
	talk.talk(1, "hob", idx)
	check(items.count_for(1, "firewood") == 0 and items.count_for(1, "roast_forage") == 2, "he takes three firewood and gives two Campfire Stew")
	check(talk.flags_of("talk-key-000001", "hob").has("quest_firewood_done"), "the quest is marked done")
	check(items.coins_of(1) == 5 and items.rep_points(1, "hob") == 1, "the reward also pays five copper and earns one reputation point")
	check(items.price_for(1, "hob", 3) == 3, "a stranger or acquaintance pays the full price")
	talk._last_msec.clear()
	talk.talk(1, "hob", 0)
	talk._last_msec.clear()
	talk.talk(1, "hob", -1)
	check(not str(said.back()["choices"]).contains("help") and not str(said.back()["choices"]).contains("firewood"), "after it is done the quest does not come back")

	# Trainer: Hob the Craftsman teaches Crafting for three stones, only at 24 (Dave 3 Dec 2026: "you must reach 24. if you go to a trainer early he
	# will tell you you are not ready yet. come back when you have some experience"; Dave 5 Dec 2026 trainer types).
	talk._last_msec.clear()
	talk.talk(1, "hob", -1)
	var early: int = (said.back()["choices"] as Array).find("Teach me a craft.")
	check(early >= 0, "a beginner asking for the lesson is answered")
	talk._last_msec.clear()
	talk.talk(1, "hob", early)
	check(str(said.back()["text"]) == "You are not ready yet. Come back when you have some experience." and int(items._skill_records(1).get("crafting", {}).get("t", 0)) == 0, "before 24 Hob says not ready yet and trains nothing")
	var rec: Dictionary = items._skill_records(1)
	rec["crafting"] = {"p": SkillWebScript.units_for(items._skills_cfg, "crafting", 22.0), "peak": 0.0, "t": 0}
	check(items.npc_train(1, "crafting", 1, "stone", 3, true) == SkillWebScript.NOT_READY, "at 22 still not ready")
	rec["crafting"] = {"p": SkillWebScript.units_for(items._skills_cfg, "crafting", 24.0), "peak": 0.0, "t": 0}
	check(items.npc_train(1, "crafting", 1, "stone", 3, true) == "not enough to pay", "no stones: cannot pay")
	check(talk.trainer_state(1, "hob") == "", "at 24 without the stones Hob neither offers the lesson nor says not ready")
	items.action(1, Net.ACT_ADMIN_GIVE, table.number_of("stone"), 0, 3, Vector3.ZERO)
	check(items.npc_train(1, "crafting", 0, "stone", 3, true) != "", "a trainer who only teaches level 0 refuses")
	talk._last_msec.clear()
	talk.talk(1, "hob", -1)
	var tidx: int = (said.back()["choices"] as Array).find("Teach me a craft.")
	check(tidx >= 0 and talk.trainer_state(1, "hob") == "ready", "with the stones and the skill the lesson is offered")
	talk._last_msec.clear()
	talk.talk(1, "hob", tidx)
	check(str(said.back()["text"]) == "What shall I teach you?" and Array(said.back()["choices"]) == ["Crafting.", "Never mind."], "he asks what to teach: Crafting, or never mind (%s)" % str(said.back()["choices"]))
	talk._last_msec.clear()
	talk.talk(1, "hob", 0)
	check(int(items._skill_records(1)["crafting"]["t"]) == 1 and items.count_for(1, "stone") == 0, "the lesson raises the training level and takes the stones")
	check(items.npc_train(1, "crafting", 1, "stone", 3, true) != "", "training twice in a row is refused")

	# A sleeping NPC mumbles from the role pool and does not open a talk; a role pool fills a kind a file lacks.
	var fallback = StaticProvider.new()
	fallback.load_dir()
	check(fallback.bark("hob", "asleep", {"recent": []}) != "" and fallback.bark("edda", "asleep", {"recent": []}) != "", "the role pools give sleeping NPCs a mumble")
	npcs.npcs["hob"]["state"] = NpcsScript.SLEEP
	said.clear()
	talk._last_msec.clear()
	talk.talk(1, "hob", -1)
	check(said.size() == 1 and bool(said[0]["ends"]) and said[0]["choices"].is_empty() and not talk._sessions.has(1), "a sleeping Hob mumbles and no talk opens")
	npcs.npcs["hob"]["state"] = NpcsScript.STAND

	# Flags survive a restart.
	var talk2 = DialogueScript.new()
	talk2.items = items
	talk2.npcs = npcs
	talk2.setup(dir)
	check(talk2.flags_of("talk-key-000001", "hob").has("quest_firewood_done"), "flags are saved")

	# A pick from a stale line (no session) is ignored; walking away drops the talk.
	talk._sessions.clear()
	var before: int = said.size()
	talk._last_msec.clear()
	talk.talk(1, "hob", 0)
	check(said.size() == before, "a choice with no open talk is ignored")

	# The NPC walked off (or the player was moved) during a talk: the pick ends the talk with "too far away", never a dead window.
	talk._last_msec.clear()
	talk.talk(1, "hob", -1)
	items.report_position(1, Vector3(0.0, 10.0, 0.0))
	before = said.size()
	talk._last_msec.clear()
	talk.talk(1, "hob", 0)
	check(said.size() == before + 1 and str(said.back()["text"]).contains("too far away") and bool(said.back()["ends"]) and not talk._sessions.has(1), "out of range mid-talk: one \"too far away\" line ends the talk")
	items.report_position(1, Vector3(npcs.markers["chair_1"]["x"] + 1.0, 10.0, npcs.markers["chair_1"]["z"]))

	# Barks are not repeated within the last five.
	var provider = talk.provider
	var ctx: Dictionary = {"recent": []}
	var seen: Dictionary = {}

	for n in 4:
		seen[provider.bark("hob", "greeting", ctx)] = true

	check(seen.size() == 4, "four greetings in a row are four different lines (%d)" % seen.size())

	# The router (step C): static while no AI, unwell when the AI is down (after the anti-flap wait), complaint then rest.
	var router = talk.router
	var clock: Array = [1000.0]
	router.now_s = func() -> float: return clock[0]
	check(router.shown_mode() == "static" and not router.is_unwell(), "with no AI the router answers from data")
	router.mode = "down"
	check(router.shown_mode() == "static", "a fresh outage is not shown at once (anti-flap)")
	clock[0] += 61.0
	check(router.shown_mode() == "unwell" and router.is_unwell(), "after the wait the NPCs are unwell")
	var sick: Dictionary = router.open("hob", {"recent": [], "hour": 10.0, "rest_key": "hob|a"})
	var complaints: Array = router.static_provider.trees["hob"]["barks"]["complaint"]
	var complained: bool = false

	for line_text in complaints:
		complained = complained or str(sick["text"]).begins_with(str(line_text))

	check(complained and bool(sick["end"]) and sick["choices"].is_empty(), "unwell: a complaint, no choices, the talk ends")
	var again_line: Dictionary = router.open("hob", {"recent": [], "hour": 10.01, "rest_key": "hob|a"})
	check(router.static_provider.trees["hob"]["barks"]["cooldown"].has(again_line["text"]), "and he rests before talking again")
	var later: Dictionary = router.open("hob", {"recent": [], "hour": 10.2, "rest_key": "hob|a"})
	check(not router.static_provider.trees["hob"]["barks"]["cooldown"].has(later["text"]), "after a few game minutes he talks again")
	router.mode = "auto"
	clock[0] += 5.0
	check(router.shown_mode() == "unwell", "recovery waits out the minimum mode time too")
	clock[0] += 61.0
	check(router.shown_mode() == "static", "then he is well again")

	# The breaker: 3 failures in 30 s open it, a success closes it.
	var ai_stub = load("res://src/stream/dialogue_provider.gd").new()
	router.ai = ai_stub
	router.report(false)
	router.report(false)
	check(not router.breaker_open(), "two failures do not open it")
	router.report(false)
	check(router.breaker_open(), "three failures in 30 s open it")
	router.report(true)
	check(not router.breaker_open(), "a success closes it")
	clock[0] += 100.0
	router.report(false)
	clock[0] += 31.0
	router.report(false)
	router.report(false)
	check(not router.breaker_open(), "failures older than 30 s do not count")

	# The dragons that talk (R-CREATURE-DRAGON-TALK): a body-less NPC moved with its animal, talked to from beside its great body; the Gold
	# talks properly only when found napping; both greet and scold with their own lines and deep voices.
	router.ai = null
	router.mode = "static"   # the router tests above left it on the AI stub: the dragons answer from their files
	var talkers = load("res://src/stream/server_talkers.gd").new()
	talkers.npcs = npcs
	talkers.dialogue = talk
	var spot: Array = [Vector3(500.0, 10.0, 500.0)]
	talkers.peer_positions = func(): return {1: spot[0]}
	talkers.setup(JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/animals.json"))["species"])
	var gold: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/animals/animals.json"))["species"]["gold_dragon"]["talker"]
	var voices_all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/npcs/voices.json")).get("voices", {})
	check(npcs.npcs.has("aurathrax") and npcs.npcs.has("argenthyra") and voices_all.has("aurathrax") and voices_all.has("argenthyra"), "both dragons are talkers with their own voices")
	check(npcs.rows_near(Vector3(500.0, 10.0, 500.0)).all(func(row): return str(row[0]) != "aurathrax"), "a dragon is never drawn as a person")
	items.report_position(1, Vector3(510.0, 10.0, 500.0))
	said.clear()
	talkers.seen(gold, Vector3(500.0, 10.0, 510.0), false)
	check(said.size() == 1 and str(said[0]["id"]) == "aurathrax" and bool(said[0]["ends"]) and said[0]["choices"].is_empty(), "walking up, the dragon says hello unasked")
	talkers.seen(gold, Vector3(500.0, 10.0, 510.0), false)
	check(said.size() == 1, "once per walk-up")
	npcs.tick(0.2)
	talk._last_msec.clear()
	talk.talk(1, "aurathrax", -1)
	check(said.size() == 2 and said[1]["choices"].size() == 2, "awake, the Gold is short with you (%s)" % str(said.back()))
	talkers.seen(gold, Vector3(505.0, 10.0, 510.0), true)
	talk._last_msec.clear()
	talk.talk(1, "aurathrax", -1)
	check(said.size() == 3 and said[2]["choices"].size() == 5, "found napping, he talks")
	talkers.struck(gold, 1)
	check(said.size() == 4 and str(said[3]["id"]) == "aurathrax" and bool(said[3]["ends"]), "a blow is scolded")

	for id in ["aurathrax", "argenthyra"]:
		for kind in ["hello", "scold", "greeting", "farewell"]:
			check(not talk.static_provider.trees[id]["barks"].get(kind, []).is_empty(), "%s has %s lines" % [id, kind])

	# Condition admin (Tom's ledger and work list, Dave 24 Dec 2026): shown only when the hook says the player's key is a server admin;
	# ServerDialogue reads ServerItems.admin_ok and is false when it is not set.
	var gate = StaticProvider.new()
	check(gate.test({"admin": true}, {"admin": func() -> bool: return true}), "admin: the choice shows")
	check(not gate.test({"admin": true}, {"admin": func() -> bool: return false}), "not an admin: hidden")
	check(not gate.test({"admin": true}, {}), "no admin hook: hidden")
	var saved_ok: Callable = items.admin_ok
	items.admin_ok = Callable()
	check(not talk._admin(1), "no admin_ok on the server: not an admin")
	items.admin_ok = func(_peer: int) -> bool: return true
	check(talk._admin(1), "admin_ok says yes: an admin")
	items.admin_ok = saved_ok

	print("dialogue tests: %d failures" % failures)
	quit(1 if failures > 0 else 0)
