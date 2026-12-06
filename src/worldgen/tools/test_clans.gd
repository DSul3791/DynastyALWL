extends SceneTree

# Clans and chat (Dave 2 Dec 2026, R-SOCIAL-CLANS, R-SOCIAL-CHAT; src/stream/server_clans.gd): found, invite, join, elders, the kick vote
# (every other elder must vote, an offline elder later, the person goes only if all said yes), leave, the save, and the three chat channels.
#   godot --headless --path . --script res://src/worldgen/tools/test_clans.gd

const ClansScript := preload("res://src/stream/server_clans.gd")
const Net := preload("res://src/stream/terrain_net.gd")

var failures: int = 0
var keys: Dictionary = {1: "ka", 2: "kb", 3: "kc", 4: "kd"}   # peer -> character key
var looks: Dictionary = {1: "Ann", 2: "Bob", 3: "Cat", 4: "Dan"}
var at: Dictionary = {1: Vector3.ZERO, 2: Vector3(30.0, 0.0, 0.0), 3: Vector3(80.0, 0.0, 0.0), 4: Vector3(10.0, 0.0, 10.0)}
var playing: Array = [1, 2, 3, 4]
var heard: Array = []      # [peer, channel, from, text]
var pages: Dictionary = {} # peer -> last page
var goals: Array = []
var clock: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func make():
	var c = ClansScript.new()
	c.key_of = func(peer): return str(keys.get(peer, ""))
	c.name_of = func(peer): return str(looks.get(peer, ""))
	c.online = func(): return playing
	c.position_of = func(peer): return at.get(peer, null)
	c.send_chat = func(peer, channel, from_name, text): heard.append([peer, channel, from_name, text])
	c.send_page = func(peer, page): pages[peer] = page
	c.goal_event = func(peer, event): goals.append([peer, event])
	c.now_ms = func(): return clock
	return c


func act(c, peer: int, kind: int, who: String = "", text: String = "") -> void:
	clock += 1000   # past every pace gap
	c.act(peer, kind, who, text)


func tag_of(c, peer: int) -> String:
	return c._tag(str(keys[peer]))


func heard_by(peer: int, channel: int) -> Array:
	return heard.filter(func(h) -> bool: return int(h[0]) == peer and int(h[1]) == channel)


func _init() -> void:
	var c = make()

	for peer in playing:
		c.joined(peer)

	# Founding: the founder is an elder; a short or taken name is refused.
	act(c, 1, Net.CLAN_FOUND, "", "Ox")
	check(c.clans.is_empty(), "a two-letter clan name is refused")
	act(c, 1, Net.CLAN_FOUND, "", "Oak Hall")
	check(c.clans.size() == 1 and bool(pages[1]["elder"]) and str(pages[1]["clan"]) == "Oak Hall", "Ann founds Oak Hall as its elder")
	check(goals.has([1, "clan_joined"]), "founding counts the clan goal")
	check(heard.any(func(h) -> bool: return str(h[3]) == "Ann founded the clan Oak Hall."), "the founding line names the founder")
	check(str(pages[1]["members"][0][1]) == "Ann", "the member list names the founder")
	check(c._display("never_named") == ClansScript.NAMELESS, "a character that never gave a name has a plain fallback, not ?")
	act(c, 2, Net.CLAN_FOUND, "", "oak hall")
	check(c.clans.size() == 1, "a second clan cannot take the same name")

	# Inviting: only an elder; the page names no character key.
	check(not JSON.stringify(pages[1]).contains("kb"), "no character key on the page")
	act(c, 1, Net.CLAN_INVITE, tag_of(c, 2))
	act(c, 1, Net.CLAN_INVITE, tag_of(c, 3))
	act(c, 2, Net.CLAN_INVITE, tag_of(c, 4))
	check((pages[2]["invites"] as Array).size() == 1, "Bob sees Ann's invite")
	var clan_id: String = str(pages[2]["invites"][0][0])
	act(c, 2, Net.CLAN_INVITE, tag_of(c, 4))
	check(not (c.clans[clan_id]["invited"] as Dictionary).has("kd"), "Bob, not in the clan, cannot invite")
	act(c, 2, Net.CLAN_ACCEPT, clan_id)
	act(c, 3, Net.CLAN_ACCEPT, clan_id)
	check((pages[1]["members"] as Array).size() == 3, "Bob and Cat joined")
	act(c, 2, Net.CLAN_INVITE, tag_of(c, 4))
	check(not (c.clans[clan_id]["invited"] as Dictionary).has("kd"), "a member who is not an elder cannot invite")

	# Chat: public to all, clan to the clan, near within 50 m.
	heard.clear()
	clock += 1000
	c.say(4, 0, "hello all")
	check(heard.size() == 4, "public reaches everyone")
	heard.clear()
	clock += 1000
	c.say(2, 1, "clan only")
	check(heard.size() == 3 and heard_by(4, 1).is_empty(), "clan chat reaches the three members only")
	heard.clear()
	clock += 1000
	c.say(1, 2, "near")
	check(heard.size() == 3 and heard_by(3, 2).is_empty(), "near chat reaches 50 m (Cat at 80 m does not hear)")
	heard.clear()
	c.say(1, 2, "too soon")
	check(heard.is_empty(), "a second line within the gap is dropped")
	clock += 1000
	c.say(1, 0, "a\nb" + "x".repeat(500))
	check(heard.size() == 4 and not str(heard[0][3]).contains("\n") and str(heard[0][3]).length() == 200, "a line is cleaned and clipped")

	# Elders and the vote: Bob made an elder; Ann starts a vote on Cat; Bob is offline and votes when he comes back.
	act(c, 1, Net.CLAN_MAKE_ELDER, tag_of(c, 2))
	check(bool(c.clans[clan_id]["members"]["kb"]["elder"]), "Bob is now an elder")
	playing = [1, 3, 4]
	act(c, 1, Net.CLAN_VOTE_KICK, tag_of(c, 3))
	check(c.clans[clan_id]["members"].has("kc"), "Cat stays while Bob has not voted")
	heard.clear()
	playing = [1, 2, 3, 4]
	c.joined(2)
	check(heard_by(2, 1).size() == 1, "Bob, back online, is told a vote waits for him")
	act(c, 3, Net.CLAN_VOTE_YES, tag_of(c, 3))
	check(c.clans[clan_id]["members"].has("kc"), "Cat, not an elder, cannot vote")
	act(c, 2, Net.CLAN_VOTE_NO, tag_of(c, 3))
	check(c.clans[clan_id]["members"].has("kc") and (c.clans[clan_id]["votes"] as Dictionary).is_empty(), "one no: the vote fails and Cat stays")
	act(c, 1, Net.CLAN_VOTE_KICK, tag_of(c, 3))
	act(c, 2, Net.CLAN_VOTE_YES, tag_of(c, 3))
	check(not c.clans[clan_id]["members"].has("kc") and not c._member_of.has("kc"), "every elder said yes: Cat is removed")

	# An elder voted on has no vote; the vote needs the other elders only.
	act(c, 2, Net.CLAN_VOTE_KICK, tag_of(c, 1))
	check(not c.clans[clan_id]["members"].has("ka"), "Bob alone decides on Ann (she has no vote): Ann is removed")

	# Saved and read back.
	var saved: Dictionary = JSON.parse_string(JSON.stringify({"clans": c.clans, "names": c.names, "tags": c.tags, "next": c.next_n}))
	var back = make()
	back.load_from(saved)
	check(back._member_of.get("kb", "") == clan_id and str(back.names.get("kb", "")) == "Bob", "the clan and names survive a restart")
	check(back._tag("kb") == tag_of(c, 2), "tags survive a restart")

	# Leaving: the last one out ends the clan.
	act(back, 2, Net.CLAN_LEAVE)
	check(back.clans.is_empty() and back._member_of.is_empty(), "the last member leaving ends the clan")

	# A clan whose only elder leaves makes its longest member an elder.
	var d = make()

	for peer in playing:
		d.joined(peer)

	act(d, 1, Net.CLAN_FOUND, "", "Fen Folk")
	var fen: String = d._member_of["ka"]
	act(d, 1, Net.CLAN_INVITE, tag_of(d, 2))
	act(d, 1, Net.CLAN_INVITE, tag_of(d, 3))
	act(d, 3, Net.CLAN_ACCEPT, fen)
	act(d, 2, Net.CLAN_ACCEPT, fen)
	act(d, 1, Net.CLAN_LEAVE)
	check(bool(d.clans[fen]["members"]["kc"]["elder"]) and not bool(d.clans[fen]["members"]["kb"]["elder"]), "Cat, the longest member, becomes the elder")

	# A vote whose other elders all leave lapses: nobody is left to agree, so the person stays.
	act(d, 3, Net.CLAN_INVITE, tag_of(d, 4))
	act(d, 4, Net.CLAN_ACCEPT, fen)
	act(d, 3, Net.CLAN_MAKE_ELDER, tag_of(d, 2))
	act(d, 3, Net.CLAN_MAKE_ELDER, tag_of(d, 4))
	act(d, 2, Net.CLAN_VOTE_KICK, tag_of(d, 3))
	act(d, 2, Net.CLAN_LEAVE)
	check(d.clans[fen]["votes"].has("kc"), "the vote still waits for Dan")
	act(d, 4, Net.CLAN_LEAVE)
	check(d.clans[fen]["members"].has("kc") and (d.clans[fen]["votes"] as Dictionary).is_empty(), "with no other elder left the vote lapses and Cat stays")

	# Two players, an invite and its Join (Dave 6 Dec 2026, live 12155: "it says hannibal invites you with no buttons"): the invited
	# player's page comes at once without asking, comes again when they rejoin, and Join puts them in the clan.
	var e = make()
	playing = [1, 2]

	for peer in playing:
		e.joined(peer)

	act(e, 1, Net.CLAN_FOUND, "", "Hill Fort")
	var fort: String = e._member_of["ka"]
	pages.erase(2)
	act(e, 1, Net.CLAN_INVITE, tag_of(e, 2))
	check(pages.has(2) and (pages[2]["invites"] as Array).size() == 1 and str(pages[2]["invites"][0][0]) == fort, "Bob's page carries Ann's invite the moment she sends it")
	check(str(pages[2]["invites"][0][2]) == "Ann" and str(pages[2]["invites"][0][1]) == "Hill Fort", "the invite names who asked and the clan")
	pages.erase(2)
	e.joined(2)
	check(pages.has(2) and (pages[2]["invites"] as Array).size() == 1, "a waiting invite comes again when Bob joins the game")
	pages.erase(1)
	e.joined(1)
	check(not pages.has(1), "a player with no invite gets no extra page on joining")
	goals.clear()
	act(e, 2, Net.CLAN_ACCEPT, fort)
	check(e._member_of.get("kb", "") == fort and str(pages[2]["clan"]) == "Hill Fort" and (pages[2]["invites"] as Array).is_empty(), "Bob presses Join and is in Hill Fort")
	check(goals.has([2, "clan_joined"]), "joining counts Bob's clan goal")

	print("test_clans: ", "PASS" if failures == 0 else "%d FAILURES" % failures)
	quit(1 if failures > 0 else 0)
