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
var unix: float = 1.0e9    # real seconds, for clan land
var lone_thing: bool = false   # a non-member's thing stands on the land asked about
var purse: int = 0             # the payer's copper (upkeep, G13 slice 3)
var roof_cover: float = 2.0     # the cover at a hall (slice 4 roof check)
var under_roof: bool = false   # the player stands under a built roof (a hall, G13 slice 2)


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

	land_tests()
	hall_tests()
	upkeep_tests()
	slice4_tests()
	print("test_clans: ", "PASS" if failures == 0 else "%d FAILURES" % failures)
	quit(1 if failures > 0 else 0)


func last_said(peer: int) -> String:
	var mine: Array = heard_by(peer, ClansScript.CLAN)
	return str(mine[-1][3]) if not mine.is_empty() else ""


# Clan land (TODO G13 slice 1, docs/design/CLAN_LAND.md): an elder claims the circle round where they stand; other clans, towns, the traders'
# camp and other players' things refuse a claim; only members build on it; give up, the wait between claims, a town over it, and the lapse.
func land_tests() -> void:
	var f = make()
	playing = [1, 2, 3]
	at = {1: Vector3(1000.0, 0.0, 0.0), 2: Vector3(30.0, 0.0, 0.0), 3: Vector3(80.0, 0.0, 0.0)}
	f.now_s = func() -> float: return unix
	f.others_in = func(_key: String, _centre: Vector3, _r: float) -> bool: return lone_thing
	f.camp_near = func(spot: Vector3, reach: float) -> bool: return Vector2(spot.x - 5000.0, spot.z).length() <= reach
	f.town_near = func(x: float, z: float, reach: float) -> bool: return Vector2(x - 3000.0, z).length() <= 200.0 + reach
	f.cfg["land_paid_days"] = 1000   # these tests are about claims, not upkeep (upkeep_tests)

	for peer in playing:
		f.joined(peer)

	act(f, 1, Net.CLAN_FOUND, "", "Oak Hall")
	act(f, 3, Net.CLAN_FOUND, "", "Elm Fen")
	act(f, 1, Net.CLAN_INVITE, tag_of(f, 2))
	act(f, 2, Net.CLAN_ACCEPT, str(f._member_of["ka"]))
	var oak: String = f._member_of["ka"]
	var elm: String = f._member_of["kc"]
	act(f, 2, Net.CLAN_CLAIM)
	check(not f.clans[oak].has("land"), "a member who is not an elder cannot claim land")
	act(f, 1, Net.CLAN_CLAIM)
	check(f.clans[oak].has("land") and int(pages[1]["land"][0]) == 30 and bool(pages[1]["land"][2]), "Ann claims 30 m round her and her page says she stands on it")
	check((pages[2]["land"] as Array).size() >= 3 and not bool(pages[2]["land"][2]) and str(pages[2]["land"][1]) == "Ann", "Bob's page shows the land and who claimed it")
	check(is_equal_approx(float(pages[1]["land"][3]), 1000.0) and not bool(pages[1]["land"][5]), "the page carries the land's centre for the map, and no hall yet")
	check(f.land_why("kc", Vector3(1010.0, 5.0, 0.0)).contains("Oak Hall"), "Cat, of another clan, may not build on Oak Hall's land")
	check(f.land_why("kb", Vector3(1010.0, 5.0, 0.0)) == "" and f.land_why("kc", Vector3(1040.0, 5.0, 0.0)) == "", "a member builds there; outside the circle is free")
	check(f.land_why("loner", Vector3(1010.0, 5.0, 0.0)) != "", "a player in no clan may not build there either")
	act(f, 1, Net.CLAN_CLAIM)
	check(last_said(1).contains("land already"), "one claim a clan")
	at[3] = Vector3(1050.0, 0.0, 0.0)
	act(f, 3, Net.CLAN_CLAIM)
	check(not f.clans[elm].has("land") and last_said(3).contains("Oak Hall"), "a claim may not overlap another clan's land")
	at[3] = Vector3(3100.0, 0.0, 0.0)
	act(f, 3, Net.CLAN_CLAIM)
	check(not f.clans[elm].has("land") and last_said(3).contains("town"), "a claim may not reach into a town's circle")
	at[3] = Vector3(5100.0, 0.0, 0.0)
	act(f, 3, Net.CLAN_CLAIM)
	check(not f.clans[elm].has("land") and last_said(3).contains("camp"), "a claim may not be within 200 m of the traders' camp")
	at[3] = Vector3(2000.0, 0.0, 0.0)
	lone_thing = true
	act(f, 3, Net.CLAN_CLAIM)
	check(not f.clans[elm].has("land") and last_said(3).contains("outside the clan"), "a claim may not hold another player's things")
	lone_thing = false
	act(f, 3, Net.CLAN_CLAIM)
	check(f.clans[elm].has("land"), "Cat claims land where nobody else's things stand")
	f.town_near = func(_x: float, _z: float, _reach: float) -> bool: return true
	check(f.land_why("kc", Vector3(1010.0, 5.0, 0.0)) == "", "a town grown over the land ends its protection there")
	f.town_near = func(x: float, z: float, reach: float) -> bool: return Vector2(x - 3000.0, z).length() <= 200.0 + reach
	act(f, 2, Net.CLAN_UNCLAIM)
	check(f.clans[oak].has("land"), "only an elder gives the land up")
	act(f, 1, Net.CLAN_UNCLAIM)
	check(not f.clans[oak].has("land") and f.land_why("kc", Vector3(1010.0, 5.0, 0.0)) == "" and (pages[2]["land"] as Array).is_empty(), "Ann gives the land up: anyone builds there, and Bob's page shows no land")
	act(f, 1, Net.CLAN_CLAIM)
	check(not f.clans[oak].has("land") and last_said(1).contains("Wait"), "a new claim waits land_gap_s after the last change")
	unix += 400.0
	act(f, 1, Net.CLAN_CLAIM)
	check(f.clans[oak].has("land"), "after the wait the clan claims again")
	unix += 20.0 * 86400.0
	f.joined(1)   # Ann plays: Oak Hall's land is kept
	unix += 20.0 * 86400.0
	playing = [1, 2]   # Cat is away: only her land can lapse (an online member keeps the land)
	f.tick(61.0)
	check(f.clans[oak].has("land") and not f.clans[elm].has("land"), "land with no member in the game for 30 days lapses; land a member visited stays")
	var saved: Dictionary = JSON.parse_string(JSON.stringify({"clans": f.clans, "names": f.names, "tags": f.tags, "next": f.next_n}))
	var g = make()
	g.now_s = func() -> float: return unix
	g.load_from(saved)
	check(g.land_why("kc", Vector3(1010.0, 5.0, 0.0)).contains("Oak Hall"), "the land is saved with the clan")
	act(f, 1, Net.CLAN_LEAVE)
	act(f, 2, Net.CLAN_LEAVE)
	check(not f.clans.has(oak) and f.land_why("kc", Vector3(1010.0, 5.0, 0.0)) == "", "a clan with no members left has no land")


# The clan hall (G13 slice 2): an elder under a roof on the clan's land makes it; the land grows from 30 m to 60 m when the bigger circle is free.
func hall_tests() -> void:
	var h = make()
	playing = [1, 2, 3]
	at = {1: Vector3(1000.0, 0.0, 0.0), 2: Vector3(30.0, 0.0, 0.0), 3: Vector3(1070.0, 0.0, 0.0)}
	h.now_s = func() -> float: return unix
	h.others_in = func(_key: String, _centre: Vector3, _r: float) -> bool: return lone_thing
	h.camp_near = func(_spot: Vector3, _reach: float) -> bool: return false
	h.roofed = func(_peer: int) -> bool: return under_roof
	lone_thing = false

	for peer in playing:
		h.joined(peer)

	act(h, 1, Net.CLAN_FOUND, "", "Ash Row")
	act(h, 3, Net.CLAN_FOUND, "", "Yew End")
	var ash: String = h._member_of["ka"]
	act(h, 1, Net.CLAN_HALL)
	check(last_said(1).contains("elder makes the hall"), "no land: no hall")
	act(h, 1, Net.CLAN_CLAIM)
	under_roof = false
	act(h, 1, Net.CLAN_HALL)
	check(not h.clans[ash]["land"].has("hall") and last_said(1).contains("roof"), "a hall needs a roof over the elder")
	under_roof = true
	at[1] = Vector3(1031.0, 0.0, 0.0)
	act(h, 1, Net.CLAN_HALL)
	check(not h.clans[ash]["land"].has("hall"), "a hall off the clan's land is refused")
	at[1] = Vector3(1010.0, 0.0, 0.0)
	act(h, 3, Net.CLAN_CLAIM)   # Yew End claims 70 m away: Ash Row's land can no longer grow to 60 m
	act(h, 1, Net.CLAN_HALL)
	check(h.clans[ash]["land"].has("hall") and int(h.clans[ash]["land"]["r"]) == 30 and last_said(1).contains("cannot grow"), "the hall is made, but a neighbour's land stops the land growing")
	act(h, 3, Net.CLAN_UNCLAIM)
	act(h, 1, Net.CLAN_HALL)
	check(int(h.clans[ash]["land"]["r"]) == 60 and bool(pages[1]["land"][5]) and int(pages[1]["land"][0]) == 60, "with the neighbour gone the hall grows the land to 60 m")
	check(is_equal_approx(float(h.clans[ash]["land"]["paid_to"]) - unix, 7.0 * 86400.0 / 3.0), "days paid at 2 copper cover a third as many days of 6-copper land")
	check(h.land_why("kc", Vector3(1050.0, 0.0, 0.0)).contains("Ash Row"), "the grown land keeps other players off")
	under_roof = false
	# Review #3053: give up and claim again gives no new free days; the clan keeps what it paid.
	var paid_to: float = float(h.clans[ash]["land"]["paid_to"])
	unix += 400.0
	act(h, 1, Net.CLAN_UNCLAIM)
	unix += 400.0
	act(h, 1, Net.CLAN_CLAIM)
	check(h.clans[ash].has("land") and is_equal_approx(float(h.clans[ash]["land"]["paid_to"]), paid_to), "a claim after giving land up keeps the paid days; no second 7 free days")
	act(h, 2, Net.CLAN_FOUND, "", "Fir Gap")
	act(h, 2, Net.CLAN_CLAIM)
	check(is_equal_approx(float(h.clans[h._member_of["kb"]]["land"]["paid_to"]) - unix, 7.0 * 86400.0), "a clan's first claim still comes with 7 paid days")


# Upkeep (G13 slice 3): a new claim comes with 7 paid days; any member pays from their purse, 30 days ahead at most; unpaid land no longer
# keeps others off but keeps its place; old land from before upkeep gets the new-claim days on load.
func upkeep_tests() -> void:
	var u = make()
	playing = [1, 2, 3]
	at = {1: Vector3(1000.0, 0.0, 0.0), 2: Vector3(1005.0, 0.0, 0.0), 3: Vector3(1200.0, 0.0, 0.0)}
	u.now_s = func() -> float: return unix
	var asked_r: Array = [0.0]
	u.others_in = func(_key: String, _centre: Vector3, r: float) -> bool:
		asked_r[0] = r
		return false
	u.camp_near = func(_spot: Vector3, _reach: float) -> bool: return false
	var paid_in: Array = []
	u.town_pay_in = func(x: float, _z: float, copper: int, _line: String) -> String:
		paid_in.append(copper)
		return "Ashford" if x < 1100.0 else ""
	u.take_coins = func(_peer: int, copper: int) -> bool:
		if copper > purse:
			return false

		purse -= copper
		return true

	for peer in playing:
		u.joined(peer)

	act(u, 1, Net.CLAN_FOUND, "", "Elm Gate")
	act(u, 1, Net.CLAN_INVITE, tag_of(u, 2))
	act(u, 2, Net.CLAN_ACCEPT, str(u._member_of["ka"]))
	var elm: String = u._member_of["ka"]
	act(u, 1, Net.CLAN_CLAIM)
	check(int(pages[1]["land"][6]) == 7 and int(pages[1]["land"][7]) == 2, "a new claim is paid 7 days; 30 m land costs 2 copper a day")
	check(is_equal_approx(float(asked_r[0]), 40.0), "a claim keeps land_clear_m 10 m from other players' things too (30 + 10 asked, %.1f)" % float(asked_r[0]))
	purse = 5
	act(u, 2, Net.CLAN_PAY, "", "7")
	check(purse == 5 and last_said(2).contains("14 copper"), "Bob cannot pay 7 days with 5 copper")
	purse = 100
	act(u, 2, Net.CLAN_PAY, "", "7")
	check(purse == 86 and int(pages[2]["land"][6]) == 14, "a member who is not an elder pays 7 days for 14 copper")
	check(paid_in == [14] and last_said(2).contains("goes to Ashford"), "land on a town's reserved land pays its upkeep into that town's funds, and the clan hears where")
	act(u, 2, Net.CLAN_PAY, "", "30")
	check(purse == 54 and int(pages[2]["land"][6]) == 30, "paid ahead 30 days at most: only 16 more days are taken")
	unix += 31.0 * 86400.0
	u.tick(61.0)
	check(u.land_why("kc", Vector3(1010.0, 0.0, 0.0)) == "" and last_said(1).contains("ran out"), "unpaid land keeps nobody off, and the clan is told once")
	act(u, 3, Net.CLAN_FOUND, "", "Oak Ring")
	at[3] = Vector3(1030.0, 0.0, 0.0)
	act(u, 3, Net.CLAN_CLAIM)
	check(not u.clans[u._member_of["kc"]].has("land"), "unpaid land still holds its place against another clan's claim")
	act(u, 2, Net.CLAN_PAY, "", "1")
	check(u.land_why("kc", Vector3(1010.0, 0.0, 0.0)).contains("Elm Gate") and purse == 52, "paying again keeps the land again")
	u.joined(2)
	check(last_said(2).contains("runs out in 1 day."), "a member who comes in with little upkeep left is told")
	u.clans[elm]["land"].erase("paid_to")
	var v = make()
	v.now_s = func() -> float: return unix
	v.load_from(JSON.parse_string(JSON.stringify({"clans": u.clans})))
	check(is_equal_approx(float(v.clans[elm]["land"]["paid_to"]), unix + 7.0 * 86400.0), "land saved before upkeep loads with 7 paid days")


# Slice 4: border words (once, with an edge margin), the upkeep warning, and the hall roof check with one hour of grace.
func slice4_tests() -> void:
	var w = make()
	playing = [1, 2, 3]
	at = {1: Vector3(1000.0, 0.0, 0.0), 2: Vector3(1005.0, 0.0, 0.0), 3: Vector3(1100.0, 0.0, 0.0)}
	w.now_s = func() -> float: return unix
	w.others_in = func(_key: String, _centre: Vector3, _r: float) -> bool: return false
	w.camp_near = func(_spot: Vector3, _reach: float) -> bool: return false
	w.roofed = func(_peer: int) -> bool: return true
	w.cover_at = func(_spot: Vector3) -> float: return roof_cover

	for peer in playing:
		w.joined(peer)

	act(w, 1, Net.CLAN_FOUND, "", "Bay Hold")
	var bay: String = w._member_of["ka"]
	act(w, 1, Net.CLAN_CLAIM)
	w.tick(1.0)
	check(last_said(1) == "You enter your clan's land.", "a member on the land hears it is the clan's land")
	heard.clear()
	at[3] = Vector3(1020.0, 0.0, 0.0)
	w.tick(1.0)
	check(last_said(3) == "You enter the land of the clan Bay Hold.", "Cat walks onto Bay Hold's land and is told whose it is")
	at[3] = Vector3(1032.0, 0.0, 0.0)
	w.tick(1.0)
	at[3] = Vector3(1029.0, 0.0, 0.0)
	w.tick(1.0)
	check(heard_by(3, ClansScript.CLAN).size() == 1, "walking along the edge says it once")
	at[3] = Vector3(1100.0, 0.0, 0.0)
	w.tick(1.0)
	at[3] = Vector3(1020.0, 0.0, 0.0)
	w.tick(1.0)
	check(heard_by(3, ClansScript.CLAN).size() == 1, "out and back in within 5 minutes: said once")
	unix += 301.0
	at[3] = Vector3(1100.0, 0.0, 0.0)
	w.tick(1.0)
	at[3] = Vector3(1020.0, 0.0, 0.0)
	w.tick(1.0)
	check(heard_by(3, ClansScript.CLAN).size() == 2, "after 5 minutes it is said again")
	unix += 301.0
	at[3] = Vector3(1032.0, 0.0, 0.0)
	w.tick(1.0)
	at[3] = Vector3(1029.0, 0.0, 0.0)
	w.tick(1.0)
	check(heard_by(3, ClansScript.CLAN).size() == 2, "a step past the edge and back is not leaving: nothing is said again")

	# The upkeep warning: once, 2 days before it runs out.
	unix += 5.1 * 86400.0
	w._lapse_in = 0.0
	w.tick(1.0)
	w._lapse_in = 0.0
	w.tick(1.0)
	check(heard_by(1, ClansScript.CLAN).filter(func(h) -> bool: return str(h[3]).contains("runs out in 2 days")).size() == 1, "members are told once, 2 days before the upkeep runs out")

	# The hall roof check: elders are told at the first check with no roof; the hall goes at the second.
	act(w, 1, Net.CLAN_HALL)
	check(int(w.clans[bay]["land"]["r"]) == 60, "the hall grows Bay Hold's land")
	roof_cover = 0.0
	w._roof_in = 0.0
	w.tick(1.0)
	check(w.clans[bay]["land"].has("hall") and last_said(1).contains("no roof"), "no roof at one check: the elder is told, the hall stays")
	roof_cover = 2.0
	w._roof_in = 0.0
	w.tick(1.0)
	roof_cover = 0.0
	w._roof_in = 0.0
	w.tick(1.0)
	check(w.clans[bay]["land"].has("hall"), "the roof came back between checks: the grace starts again")
	w._roof_in = 0.0
	w.tick(1.0)
	check(not w.clans[bay]["land"].has("hall") and int(w.clans[bay]["land"]["r"]) == 30, "no roof at two checks in a row: the hall is lost and the land is 30 m")
	roof_cover = 2.0
