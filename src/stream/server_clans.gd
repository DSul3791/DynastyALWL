extends RefCounted

# Clans and chat (Dave 2 Dec 2026, R-SOCIAL-CLANS and R-SOCIAL-CHAT; QA #22). A character is in one clan or none. A clan has members and
# elders, nothing more: whoever founded it is simply an elder. An elder invites anyone, raises a member to elder, and starts a vote to remove
# someone; every other elder must vote, those offline when they next come online, and when the last one has voted the person goes only if
# all said yes. Thread picks (the coordinator's to change): a clan is founded from the Journal's Clan page with a name; only elders invite;
# anyone may leave; the person being voted on has no vote; a clan left with no elder makes its longest member one; an empty clan is gone.
# Chat: public (everyone on the server), clan, and near (within chat.json near_m of the speaker). Saved in clans.json (world state).
# Character keys are their login and are never sent to another client: each character has a short tag here instead.
# Clan land (TODO G13 slice 1, docs/design/CLAN_LAND.md; Claude's picks, open to Dave): an elder claims a circle of land_r_m round where they
# stand. On it only clan members place permanent things (server_items._others_near asks land_why). One claim a clan; land of a clan with no
# member in the game for land_lapse_days lapses; a town that grows over it ends its protection there.

const ItemsScript := preload("res://src/stream/server_items.gd")
const PlayersScript := preload("res://src/stream/server_players.gd")
const FILE := "clans.json"
const CFG_PATH := "res://data/chat.json"
const SAVE_EVERY_S := 30.0
const NAMELESS := "A nameless traveller"
const PUBLIC := 0
const CLAN := 1
const NEAR := 2
const CHANNEL_NAMES := ["Public", "Clan", "Near"]
const Net := preload("res://src/stream/terrain_net.gd")
const ASK := Net.CLAN_ASK
const FOUND := Net.CLAN_FOUND
const INVITE := Net.CLAN_INVITE
const ACCEPT := Net.CLAN_ACCEPT
const DECLINE := Net.CLAN_DECLINE
const LEAVE := Net.CLAN_LEAVE
const MAKE_ELDER := Net.CLAN_MAKE_ELDER
const VOTE_KICK := Net.CLAN_VOTE_KICK
const VOTE_YES := Net.CLAN_VOTE_YES
const VOTE_NO := Net.CLAN_VOTE_NO
const CLAIM := Net.CLAN_CLAIM
const UNCLAIM := Net.CLAN_UNCLAIM
const HALL := Net.CLAN_HALL
const PAY := Net.CLAN_PAY
const DAY_S := 86400.0
const NpcCamp := preload("res://src/shared/npc_camp.gd")
const LAPSE_CHECK_S := 60.0
const BORDER_S := 1.0           # how often the border words are looked for (slice 4)
const BORDER_EDGE_M := 5.0      # a player leaves land only this far past its edge, so walking along it says nothing again
const BORDER_GAP_S := 300.0     # one border line per player per land in this many real seconds
const ROOF_CHECK_S := 3600.0    # how often a hall's roof is checked (real seconds)
const ROOF_NEAR_M := 150.0      # a hall is checked only with a player this near (a cave or tunnel roof is known only near players)
const WARN_DAYS := 2.0          # members are told once when this many paid days are left

var cfg: Dictionary = {"near_m": 50.0, "max_chars": 200, "gap_s": 0.5, "clan_name_min": 3, "clan_name_max": 24, "land_r_m": 30.0, "land_camp_m": 200.0, "land_gap_s": 300.0, "land_lapse_days": 30.0, "land_hall_r_m": 60.0, "land_upkeep": 2, "land_hall_upkeep": 6, "land_paid_days": 7, "land_most_days": 30}
var store_dir: String = ""      # "" = not saved (tests)
var key_of: Callable            # (peer) -> character key, "" none
var name_of: Callable           # (peer) -> character name as its client shows it
var online: Callable            # () -> Array of peers playing now
var position_of: Callable       # (peer) -> Vector3 or null
var send_chat: Callable         # (peer, channel, from name, text)
var send_page: Callable         # (peer, page Dictionary)
var goal_event: Callable        # (peer, event)
var unstuck: Callable           # (peer): the line "/unstuck" (server_items.unstuck, R-PLAYER-UNSTUCK); never said aloud
var town_name: Callable         # (peer, name) -> what the player is told: the line "/townname <name>" (ServerTown.rename); never said aloud
var now_ms: Callable = func() -> int: return Time.get_ticks_msec()
var now_s: Callable = func() -> float: return Time.get_unix_time_from_system()   # real time, for land: it is saved
var town_near: Callable         # (x, z, reach_m) -> bool: a town's built circle comes within reach_m of x, z (server_town); unset: no towns
var others_in: Callable         # (key, Vector3 centre, r) -> bool: something owned by a player outside key's clan stands within r (server_items)
var take_coins: Callable       # (peer, copper) -> bool: takes copper out of the player's purse, all or nothing (server_items.take_coins)
var cover_at: Callable         # (Vector3) -> float: 1.5 or more under a built roof (terrain_server: flora.roofed only; a cave or dug tunnel is no hall); unset: halls are not checked
var town_pay_in: Callable      # (x, z, copper, line) -> String: a town whose reserved land holds x, z takes the copper into its funds and its name comes back; "" none (server_town.pay_in)
var roofed: Callable           # (peer) -> bool: the player stands under a built roof (server_items cover_at); unset: never (no hall)
var camp_near: Callable = func(at: Vector3, reach_m: float) -> bool: return Vector2(at.x, at.z).distance_to(NpcCamp.tree_spot()) <= reach_m or NpcCamp.within_keep(at)

var clans: Dictionary = {}      # clan id -> {"name", "members": {key: {"elder": bool, "n": join order}}, "invited": {key: inviter name}, "votes": {target key: {voter key: bool}},
								#   "land": {"x", "z", "r", "by": claimer name, "seen": unix s a member was last in the game, "hall": {"x", "y", "z"} once made, "paid_to": unix s the upkeep is paid to, "unkept": the clan was told it ran out} (none: no land), "land_t": unix s of the last claim or give-up}
var names: Dictionary = {}      # key -> the character's last known name
var tags: Dictionary = {}       # key -> its tag
var next_n: int = 1
var _member_of: Dictionary = {} # key -> clan id (made from clans)
var _by_tag: Dictionary = {}    # tag -> key
var _said_ms: Dictionary = {}   # peer -> ms of its last chat line
var _acted_ms: Dictionary = {}  # peer -> ms of its last clan act
var _dirty: bool = false
var _save_in: float = SAVE_EVERY_S
var _lapse_in: float = LAPSE_CHECK_S
var _border_in: float = BORDER_S
var _roof_in: float = ROOF_CHECK_S
var _on_land: Dictionary = {}   # peer -> the clan id of the land it stands on (border words)
var _border_said: Dictionary = {}   # peer -> {clan id: unix s of the last border line}
var _unreadable: bool = false   # clans.json is there but could not be read: never written over


func _init() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CFG_PATH)) if FileAccess.file_exists(CFG_PATH) else null

	if typeof(parsed) == TYPE_DICTIONARY:
		for k in cfg:
			if parsed.has(k):
				cfg[k] = parsed[k]


# ------------------------------------------------------------------------------------------------ chat

# A chat line from a player. Clipped and cleaned here, never trusted; one line per gap_s.
func say(peer: int, channel: int, raw: String) -> void:
	var key: String = _key(peer)
	var text: String = _clean(raw, int(cfg["max_chars"]))
	_note_name(peer)

	if key == "" or text == "" or channel < PUBLIC or channel > NEAR or not _pace(_said_ms, peer, float(cfg["gap_s"])):
		return

	if text.to_lower() in ["/unstuck", "/stuck"]:
		if unstuck.is_valid():
			unstuck.call(peer)

		return

	if text.to_lower() == "/townname" or text.to_lower().begins_with("/townname "):   # town founding review S6: name the town you stand in
		var said: String = str(town_name.call(peer, text.substr(9).strip_edges())) if town_name.is_valid() else ""

		if said != "":
			send_chat.call(peer, channel, "", said)

		return

	var who: String = _name(peer)

	match channel:
		PUBLIC:
			for other in _online():
				send_chat.call(other, PUBLIC, who, text)
		CLAN:
			var id: String = str(_member_of.get(key, ""))

			if id == "":
				send_chat.call(peer, CLAN, "", "You are not in a clan. Open your Journal's Clan page (L): it says how to found a clan or join one.")
				return

			_tell_clan(id, CLAN, who, text)
		NEAR:
			var at: Variant = position_of.call(peer)

			if at == null:
				return

			for other in _online():
				var there: Variant = position_of.call(other)

				if there != null and (there as Vector3).distance_to(at) <= float(cfg["near_m"]):
					send_chat.call(other, NEAR, who, text)


# Both characters are in the same clan (R-BUILD-NO-WALL-IN: a clan mate may build round you).
func same_clan(a: String, b: String) -> bool:
	return a != "" and b != "" and str(_member_of.get(a, "")) != "" and str(_member_of.get(a, "")) == str(_member_of.get(b, ""))


static func _clean(raw: String, most: int) -> String:
	raw = raw.left(most * 4)
	var out: String = ""

	for i in raw.length():
		var c: int = raw.unicode_at(i)
		out += " " if c < 32 or c == 127 else raw[i]

	return out.strip_edges().left(most)


# ------------------------------------------------------------------------------------------------ clans

# A player's clan action from the Clan page. Every rule is checked here.
func act(peer: int, kind: int, who: String, text: String) -> void:
	var key: String = _key(peer)

	if key == "" or not _pace(_acted_ms, peer, 0.15):
		return

	_note_name(peer)

	var id: String = str(_member_of.get(key, ""))
	var mine: Dictionary = clans.get(id, {})
	var elder: bool = not mine.is_empty() and bool(mine["members"][key]["elder"])
	var target: String = str(_by_tag.get(who, ""))

	match kind:
		FOUND:
			var clan_name: String = _clean(text, int(cfg["clan_name_max"]))

			if id != "":
				_refuse(peer, "Leave your clan before you found another.")
				return

			if clan_name.length() < int(cfg["clan_name_min"]):
				_refuse(peer, "A clan's name needs at least %d letters." % int(cfg["clan_name_min"]))
				return

			for other in clans.values():
				if str(other["name"]).to_lower() == clan_name.to_lower():
					_refuse(peer, "There is already a clan called %s." % clan_name)
					return

			id = "k%d" % next_n
			next_n += 1
			clans[id] = {"name": clan_name, "members": {}, "invited": {}, "votes": {}}
			_join(id, key, true)
			_tell_clan(id, CLAN, "", "%s founded the clan %s." % [_display(key), clan_name])
		INVITE:
			if not elder or target == "" or _member_of.has(target) or (mine["invited"] as Dictionary).has(target):
				_refuse(peer, "Only a clan elder can invite, and only someone not in a clan.")
				return

			mine["invited"][target] = _name(peer)
			_dirty = true
			_tell_key(target, CLAN, "", "%s invites you to the clan %s. Open your Journal's Clan page (L) and press Join." % [_name(peer), mine["name"]])
			_tell_clan(id, CLAN, "", "%s invited %s." % [_name(peer), _display(target)])

			for target_peer in _peers_of(target):
				_send_page(target_peer)   # the invited player's page carries the invite now: their screen says so and an open Clan page shows Join
		ACCEPT:
			var asked: Dictionary = clans.get(who, {})

			if id != "" or asked.is_empty() or not (asked["invited"] as Dictionary).has(key):
				_send_page(peer)
				return

			_join(who, key, false)
			_tell_clan(who, CLAN, "", "%s joined the clan." % _name(peer))
		DECLINE:
			if clans.has(who):
				clans[who]["invited"].erase(key)
				_dirty = true
		LEAVE:
			if id == "":
				_send_page(peer)
				return

			_tell_clan(id, CLAN, "", "%s left the clan." % _name(peer))
			_remove(id, key)
		MAKE_ELDER:
			if not elder or not (mine["members"] as Dictionary).has(target) or bool(mine["members"][target]["elder"]):
				_send_page(peer)
				return

			mine["members"][target]["elder"] = true
			_dirty = true
			_tell_clan(id, CLAN, "", "%s is now a clan elder." % _display(target))
			_settle(id)
		VOTE_KICK:
			if not elder or target == key or not (mine["members"] as Dictionary).has(target) or (mine["votes"] as Dictionary).has(target):
				_send_page(peer)
				return

			mine["votes"][target] = {key: true}
			_dirty = true
			_tell_clan_elders(id, "%s asks the elders to vote on removing %s from the clan. Vote on the Clan page in your Journal." % [_name(peer), _display(target)])
			_settle(id)
		VOTE_YES, VOTE_NO:
			if not elder or target == key or not (mine["votes"] as Dictionary).has(target):
				_send_page(peer)
				return

			mine["votes"][target][key] = kind == VOTE_YES
			_dirty = true
			_settle(id)
		CLAIM:
			var why: String = _claim_why(peer, key, id, elder)

			if why != "":
				_refuse(peer, why)
				return

			var spot: Vector3 = position_of.call(peer)
			mine["land"] = {"x": snappedf(spot.x, 0.1), "z": snappedf(spot.z, 0.1), "r": float(cfg["land_r_m"]), "by": _name(peer), "seen": float(now_s.call()),
				"paid_to": float(mine["paid_to"]) if mine.has("paid_to") else float(now_s.call()) + float(cfg["land_paid_days"]) * DAY_S}   # the clan's first claim comes with some paid days (slice 3); a later claim keeps what the clan paid (G13 review: no free days by give up and claim again)
			mine["land_t"] = float(now_s.call())
			_dirty = true
			_tell_clan(id, CLAN, "", "%s claimed land for the clan: a circle of %d m round where they stood. Only clan members build there." % [_name(peer), int(cfg["land_r_m"])])
		UNCLAIM:
			if not elder or not mine.has("land"):
				_send_page(peer)
				return

			mine["paid_to"] = float(mine["land"].get("paid_to", float(now_s.call())))   # kept for the next claim (G13 review)
			mine.erase("land")
			mine["land_t"] = float(now_s.call())
			_dirty = true
			_tell_clan(id, CLAN, "", "%s gave up the clan's land. Anyone may build there now." % _name(peer))
		PAY:
			var land: Dictionary = mine.get("land", {})
			var now: float = float(now_s.call())
			var room: int = int(floor((now + float(cfg["land_most_days"]) * DAY_S - maxf(float(land.get("paid_to", now)), now)) / DAY_S)) if not land.is_empty() else 0
			var days: int = mini(clampi(int(text), 1, int(cfg["land_most_days"])), room)
			var cost: int = days * upkeep_of(land)

			if land.is_empty() or days <= 0:
				_refuse(peer, "Your clan has no land to pay for." if land.is_empty() else "The land is paid %d days ahead already, the most it can be." % int(cfg["land_most_days"]))
				return

			if not take_coins.is_valid() or not bool(take_coins.call(peer, cost)):
				_refuse(peer, "You need %d copper in your purse to pay %s of upkeep." % [cost, _days(days)])
				return

			land["paid_to"] = maxf(float(land.get("paid_to", now)), now) + days * DAY_S
			var town: String = str(town_pay_in.call(float(land["x"]), float(land["z"]), cost, "%s paid %d copper of land upkeep" % [str(mine["name"]), cost])) if town_pay_in.is_valid() else ""   # land on a town's reserved land pays that town (slice 4 item 4)
			land.erase("unkept")

			if float(land["paid_to"]) - now > WARN_DAYS * DAY_S:
				land.erase("warned")

			_dirty = true
			_tell_clan(id, CLAN, "", "%s paid %d copper: the clan's land is kept %s more.%s" % [_name(peer), cost, _days(days), " The copper goes to %s, whose land it lies on." % town if town != "" else ""])
		HALL:
			var at: Variant = position_of.call(peer)
			var land: Dictionary = mine.get("land", {})

			if not elder or land.is_empty() or at == null or Vector2((at as Vector3).x - float(land["x"]), (at as Vector3).z - float(land["z"])).length() > float(land["r"]):
				_refuse(peer, "An elder makes the hall from inside a building on the clan's land.")
				return

			if not roofed.is_valid() or not bool(roofed.call(peer)):
				_refuse(peer, "The hall must have a roof. Stand inside a building on the clan's land, under its roof.")
				return

			var spot: Vector3 = at
			land["hall"] = {"x": snappedf(spot.x, 0.1), "y": snappedf(spot.y, 0.1), "z": snappedf(spot.z, 0.1)}   # y: a later roof check asks the cover at the hall's height
			_dirty = true
			var big: float = float(cfg["land_hall_r_m"])
			var why: String = _circle_why(key, id, Vector3(float(land["x"]), 0.0, float(land["z"])), big) if float(land["r"]) < big else ""

			if float(land["r"]) < big and why == "":
				var small_rate: int = upkeep_of(land)
				land["r"] = big
				var now_paid: float = float(now_s.call())

				if float(land.get("paid_to", now_paid)) > now_paid:   # days paid at the small land's rate cover fewer days of the big land
					land["paid_to"] = now_paid + (float(land["paid_to"]) - now_paid) * float(small_rate) / float(maxi(upkeep_of(land), 1))
				_tell_clan(id, CLAN, "", "%s made the clan's hall. The clan's land is now %d m round where it was claimed." % [_name(peer), int(big)])
			elif why != "":
				_tell_clan(id, CLAN, "", "%s made the clan's hall, but the land cannot grow to %d m: %s" % [_name(peer), int(big), why])
			else:
				_tell_clan(id, CLAN, "", "%s moved the clan's hall." % _name(peer))

	if kind in [INVITE, MAKE_ELDER, VOTE_KICK, VOTE_YES, VOTE_NO, CLAIM, UNCLAIM, HALL, PAY]:
		_pages(id)   # every member's open Clan page shows the change (new elder, a vote's buttons and count)

	_send_page(peer)


# Why this elder cannot claim land where they stand now, "" when they can.
func _claim_why(peer: int, key: String, id: String, elder: bool) -> String:
	if id == "" or not elder:
		return "Only a clan elder can claim land for the clan."

	if clans[id].has("land"):
		return "Your clan has land already. Give it up first to claim land in another place."

	if float(now_s.call()) - float(clans[id].get("land_t", -1.0e12)) < float(cfg["land_gap_s"]):
		return "Your clan changed its land a short time ago. Wait a few minutes, then try again."

	var at: Variant = position_of.call(peer)

	if at == null:
		return "The game does not know where you are yet. Try again in a moment."

	return _circle_why(key, id, at, float(cfg["land_r_m"]))


# Why the clan id may not hold a circle of r round spot, "" when it may: other clans' land, a town, a camp, other players' things.
func _circle_why(key: String, id: String, spot: Vector3, r: float) -> String:
	for other in clans:
		var land: Dictionary = clans[other].get("land", {})

		if other != id and not land.is_empty() and Vector2(spot.x - float(land["x"]), spot.z - float(land["z"])).length() < r + float(land["r"]):
			return "That is too close to the land of the clan %s." % clans[other]["name"]

	if town_near.is_valid() and bool(town_near.call(spot.x, spot.z, r)):
		return "That is too close to a town. Clan land cannot reach into a town."

	if camp_near.is_valid() and bool(camp_near.call(spot, float(cfg["land_camp_m"]))):
		return "That is too close to a camp. Claim land at least %d m from the traders' camp and outside every camp's ground, so new players have room to build." % int(cfg["land_camp_m"])

	if others_in.is_valid() and bool(others_in.call(key, spot, r + float(cfg.get("land_clear_m", 10.0)))):   # a neighbour keeps room round their things (plan pass 2)
		return "Someone outside the clan has things on this land or within %d m of it. Claim land where only your clan's things stand." % int(cfg.get("land_clear_m", 10.0))

	return ""


# Why this character may not put a permanent thing at spot: another clan's land (G13), "" when free. A town's built circle that grew over the
# land ends the protection there (the town's own rules hold).
func land_why(key: String, spot: Vector3) -> String:
	var own: String = str(_member_of.get(key, ""))

	for id in clans:
		var land: Dictionary = clans[id].get("land", {})

		if id == own or land.is_empty() or Vector2(spot.x - float(land["x"]), spot.z - float(land["z"])).length() > float(land["r"]) or not kept(land):
			continue

		if town_near.is_valid() and bool(town_near.call(spot.x, spot.z, 0.0)):
			return ""

		return "This is the land of the clan %s. Only its members build here. Ask one of them to invite you." % clans[id]["name"]

	return ""


static func _days(n: int) -> String:
	return "1 day" if n == 1 else "%d days" % n


# Copper a real day the land costs: more once the clan has a hall and the bigger land (slice 3).
func upkeep_of(land: Dictionary) -> int:
	return int(cfg["land_hall_upkeep"]) if float(land.get("r", 0.0)) > float(cfg["land_r_m"]) else int(cfg["land_upkeep"])


# The land's upkeep is paid: unkept land keeps its place (no other clan claims over the clan's buildings) but no longer stops others building.
func kept(land: Dictionary) -> bool:
	return float(now_s.call()) <= float(land.get("paid_to", 1.0e18))


# Land of a clan with no member in the game for land_lapse_days is given up (an abandoned claim never holds land for ever).
func _lapse_land() -> void:
	var now: float = float(now_s.call())

	for peer in _online():   # a member who stays in the game for days keeps the land too
		var own: String = str(_member_of.get(_key(peer), ""))

		if own != "" and clans[own].has("land"):
			clans[own]["land"]["seen"] = now

	for id in clans:
		var land: Dictionary = clans[id].get("land", {})

		if not land.is_empty() and kept(land) and float(land.get("paid_to", 1.0e18)) - now <= WARN_DAYS * DAY_S and not land.has("warned"):   # said once, before it runs out
			land["warned"] = true
			_dirty = true
			_tell_clan(id, CLAN, "", "The upkeep of the clan's land runs out in %s. Pay upkeep on the Clan page to keep it." % _days(int(ceil((float(land["paid_to"]) - now) / DAY_S))))

		if not land.is_empty() and not kept(land) and not land.has("unkept"):   # the upkeep ran out: said once
			land["unkept"] = true
			_dirty = true
			_tell_clan(id, CLAN, "", "The upkeep of the clan's land ran out. Others may build there now. Pay upkeep on the Clan page to keep it again.")
			_pages(id)

		if not land.is_empty() and now - float(land.get("seen", now)) > float(cfg["land_lapse_days"]) * 86400.0:
			clans[id].erase("land")
			_dirty = true
			_tell_clan(id, CLAN, "", "No member came into the game for %d days, so the clan's land lapsed. Anyone may build there now." % int(cfg["land_lapse_days"]))
			_pages(id)


# Border words (slice 4): a player who walks onto kept land is told once whose it is. No pointer or distance (R-MAP-NO-GPS).
func _borders() -> void:
	if not position_of.is_valid():
		return

	var now: float = float(now_s.call())

	for peer in _online():
		var at: Variant = position_of.call(peer)

		if at == null:
			continue

		var spot: Vector3 = at
		var was: String = str(_on_land.get(peer, ""))
		var here: String = was if was != "" and _on_kept_land(was, spot, BORDER_EDGE_M) else ""

		if here == "":
			for id in clans:
				if _on_kept_land(id, spot, 0.0):
					here = id
					break

		if here == was:
			continue

		if here == "":
			_on_land.erase(peer)
			continue

		_on_land[peer] = here
		var said: Dictionary = _border_said.get(peer, {})

		if now - float(said.get(here, -1.0e12)) < BORDER_GAP_S:
			continue

		said[here] = now
		_border_said[peer] = said
		send_chat.call(peer, CLAN, "", "You enter your clan's land." if str(_member_of.get(_key(peer), "")) == here else "You enter the land of the clan %s." % clans[here]["name"])


func _on_kept_land(id: String, spot: Vector3, edge_m: float) -> bool:
	var land: Dictionary = clans.get(id, {}).get("land", {})
	return not land.is_empty() and kept(land) and Vector2(spot.x - float(land["x"]), spot.z - float(land["z"])).length() <= float(land["r"]) + edge_m


# Hall roof check (slice 4): a hall whose roof is gone at two checks in a row is lost; the land goes back to land_r_m. The elders hear of it
# at the first check, so a roof piece swapped while rebuilding costs nothing. Only with a player near (a cave's roof is known only there).
func _check_halls() -> void:
	if not cover_at.is_valid():
		return

	for id in clans:
		var land: Dictionary = clans[id].get("land", {})
		var hall: Dictionary = land.get("hall", {})

		if hall.is_empty() or not hall.has("y"):
			continue   # a hall saved without its height is not checked until it is made again

		var at: Vector3 = Vector3(float(hall["x"]), float(hall["y"]), float(hall["z"]))

		if not _online().any(func(peer) -> bool: return position_of.call(peer) != null and (position_of.call(peer) as Vector3).distance_to(at) <= ROOF_NEAR_M):
			continue

		if float(cover_at.call(at)) >= 1.5:
			hall.erase("no_roof")
			continue

		_dirty = true

		if not hall.has("no_roof"):
			hall["no_roof"] = true
			_tell_clan_elders(id, "The clan's hall has no roof. Put a roof over it within the hour, or the hall is lost and the land gets smaller.")
			continue

		land.erase("hall")
		land["r"] = float(cfg["land_r_m"])
		_tell_clan(id, CLAN, "", "The clan's hall had no roof, so it is lost. The land is %d m again. An elder can make a new hall under a roof." % int(cfg["land_r_m"]))
		_pages(id)


func _refuse(peer: int, why: String) -> void:
	send_chat.call(peer, CLAN, "", why)
	_send_page(peer)


func _join(id: String, key: String, elder: bool) -> void:
	for other in clans:
		clans[other]["invited"].erase(key)

	clans[id]["members"][key] = {"elder": elder, "n": next_n}
	next_n += 1
	_member_of[key] = id
	_dirty = true

	for peer in _peers_of(key):
		if goal_event.is_valid():
			goal_event.call(peer, "clan_joined")

	_pages(id)


func _remove(id: String, key: String) -> void:
	var clan: Dictionary = clans[id]
	clan["members"].erase(key)
	clan["votes"].erase(key)
	_member_of.erase(key)
	_dirty = true

	for target in clan["votes"]:
		clan["votes"][target].erase(key)

	for peer in _peers_of(key):
		_send_page(peer)

	if (clan["members"] as Dictionary).is_empty():
		clans.erase(id)
		return

	if _elders(id).is_empty():   # the longest member becomes an elder, so a clan is never left without one
		var first: String = ""

		for member in clan["members"]:
			if first == "" or int(clan["members"][member]["n"]) < int(clan["members"][first]["n"]):
				first = member

		clan["members"][first]["elder"] = true
		_tell_clan(id, CLAN, "", "%s is now a clan elder." % _display(first))

	_settle(id)
	_pages(id)


func _elders(id: String) -> Array:
	var out: Array = []

	for member in clans[id]["members"]:
		if bool(clans[id]["members"][member]["elder"]):
			out.append(member)

	return out


# Ends every vote whose elders have all voted: the person goes only if every one said yes.
func _settle(id: String) -> void:
	if not clans.has(id):
		return

	var clan: Dictionary = clans[id]

	for target in (clan["votes"] as Dictionary).keys():
		if not clans.has(id) or not (clan["votes"] as Dictionary).has(target):
			continue

		var ballots: Dictionary = clan["votes"][target]
		var all_yes: bool = true
		var waiting: bool = false
		var voters: int = 0

		for elder in _elders(id):
			if elder == target:
				continue

			voters += 1

			if not ballots.has(elder):
				waiting = true
			elif not bool(ballots[elder]):
				all_yes = false

		if waiting:
			continue

		clan["votes"].erase(target)
		_dirty = true

		if voters == 0:   # every other elder left: nobody is left to agree, so the vote lapses and the person stays
			_tell_clan(id, CLAN, "", "The vote on %s lapsed: no other elder is left to vote." % _display(target))
			_pages(id)
		elif all_yes:
			_tell_clan(id, CLAN, "", "The elders agreed: %s is removed from the clan." % _display(target))
			_tell_key(target, CLAN, "", "The elders of %s removed you from the clan." % clan["name"])
			_remove(id, target)
		else:
			_tell_clan(id, CLAN, "", "The vote failed: %s stays in the clan." % _display(target))
			_pages(id)


# A character came into the game (its look arrived, with its name): its name is kept and it hears of votes and invites waiting for it.
func joined(peer: int) -> void:
	var key: String = _key(peer)

	if key == "":
		return

	_note_name(peer)
	_tag(key)
	var id: String = str(_member_of.get(key, ""))

	if id != "" and clans[id].has("land"):
		var land: Dictionary = clans[id]["land"]
		land["seen"] = float(now_s.call())   # a member is in the game: the land is kept (_lapse_land)
		_dirty = true
		var left: float = float(land.get("paid_to", 1.0e18)) - float(now_s.call())

		if left <= 0.0:   # said again to each member who comes in: the word when it ran out may have reached nobody
			send_chat.call(peer, CLAN, "", "The upkeep of the clan's land is not paid. Others may build there. Pay upkeep on the Clan page.")
		elif left <= 2.0 * DAY_S:
			send_chat.call(peer, CLAN, "", "The upkeep of the clan's land runs out in %s. Pay upkeep on the Clan page." % _days(int(ceil(left / DAY_S))))

		if bool(clans[id]["members"][key]["elder"]) and bool(land.get("hall", {}).get("no_roof", false)):   # the roof word may have reached no elder
			send_chat.call(peer, CLAN, "", "The clan's hall has no roof. Put a roof over it, or the hall is lost and the land gets smaller.")

	if id != "" and bool(clans[id]["members"][key]["elder"]):
		for target in clans[id]["votes"]:
			if target != key and not (clans[id]["votes"][target] as Dictionary).has(key):
				send_chat.call(peer, CLAN, "", "A vote on removing %s from the clan waits for you on the Clan page in your Journal." % _display(target))

	var asked: bool = false

	for other in clans:
		if (clans[other]["invited"] as Dictionary).has(key) and id == "":
			send_chat.call(peer, CLAN, "", "%s invites you to the clan %s. Open your Journal's Clan page (L) and press Join." % [clans[other]["invited"][key], clans[other]["name"]])
			asked = true

	if asked or (id != "" and clans[id].has("land")):
		_send_page(peer)   # an invite that waited while they were away is said on their screen too; a member's map draws the clan's land from it


# The Clan page as this player sees it (protocol 172): no character keys, only tags.
func page_of(peer: int) -> Dictionary:
	var key: String = _key(peer)
	var id: String = str(_member_of.get(key, ""))
	var page: Dictionary = {"clan": "", "elder": false, "members": [], "votes": [], "invites": [], "free": [], "land": []}
	var on: Dictionary = {}

	for other in _online():
		on[_key(other)] = true

	if id != "":
		var clan: Dictionary = clans[id]
		page["clan"] = clan["name"]
		page["elder"] = bool(clan["members"][key]["elder"])
		var order: Array = (clan["members"] as Dictionary).keys()
		order.sort_custom(func(a, b) -> bool: return int(clan["members"][a]["n"]) < int(clan["members"][b]["n"]))

		for member in order:
			page["members"].append([_tag(member), str(_display(member)), bool(clan["members"][member]["elder"]), on.has(member), member == key])

		for target in clan["votes"]:
			var ballots: Dictionary = clan["votes"][target]
			var yes: int = ballots.values().count(true)
			var needed: int = _elders(id).filter(func(e) -> bool: return e != target).size()
			page["votes"].append([_tag(target), str(_display(target)), page["elder"] and target != key and not ballots.has(key), yes, needed])

		var land: Dictionary = clan.get("land", {})
		var here: Variant = position_of.call(peer) if position_of.is_valid() else null

		if not land.is_empty():   # [radius m, who claimed it, this player stands on it, x, z, a hall is made]: x and z only draw the land on the map (no HUD pointer, R-MAP-NO-GPS)
			page["land"] = [int(land["r"]), str(land["by"]), here != null and Vector2((here as Vector3).x - float(land["x"]), (here as Vector3).z - float(land["z"])).length() <= float(land["r"]),
				float(land["x"]), float(land["z"]), land.has("hall"), maxi(0, int(ceil((float(land.get("paid_to", 0.0)) - float(now_s.call())) / DAY_S))), upkeep_of(land)]

		if page["elder"]:
			for other_key in on:
				if other_key != "" and not _member_of.has(other_key) and not (clan["invited"] as Dictionary).has(other_key):
					page["free"].append([_tag(other_key), str(_display(other_key))])
	else:
		for other in clans:
			if (clans[other]["invited"] as Dictionary).has(key):
				page["invites"].append([other, str(clans[other]["name"]), str(clans[other]["invited"][key])])

	return page


func _send_page(peer: int) -> void:
	if send_page.is_valid():
		send_page.call(peer, page_of(peer))


func _pages(id: String) -> void:
	if not clans.has(id):
		return

	for member in clans[id]["members"]:
		for peer in _peers_of(member):
			_send_page(peer)


func _tell_clan(id: String, channel: int, who: String, text: String) -> void:
	if clans.has(id):
		for member in clans[id]["members"]:
			_tell_key(member, channel, who, text)


func _tell_clan_elders(id: String, text: String) -> void:
	for elder in _elders(id):
		_tell_key(elder, CLAN, "", text)


func _tell_key(key: String, channel: int, who: String, text: String) -> void:
	for peer in _peers_of(key):
		send_chat.call(peer, channel, who, text)


func _peers_of(key: String) -> Array:
	return _online().filter(func(peer) -> bool: return _key(peer) == key)


func _online() -> Array:
	return online.call() if online.is_valid() else []


func _key(peer: int) -> String:
	return str(key_of.call(peer)) if key_of.is_valid() else ""


func _name(peer: int) -> String:
	return _display(_key(peer))


# The name a character is shown by: the one its client last gave, or "A nameless traveller" for one that never gave one.
func _display(key: String) -> String:
	var known: String = str(names.get(key, ""))
	return known if known != "" else NAMELESS


# Keeps the name this peer's client gave (its look), so the clan lists show it while it is offline too.
func _note_name(peer: int) -> void:
	var key: String = _key(peer)
	var now: String = PlayersScript.clean_name(str(name_of.call(peer))) if name_of.is_valid() else ""

	if key != "" and now != "" and str(names.get(key, "")) != now:
		names[key] = now
		_dirty = true


func _tag(key: String) -> String:
	if not tags.has(key):
		tags[key] = "c%d" % next_n
		next_n += 1
		_dirty = true

	_by_tag[str(tags[key])] = key
	return str(tags[key])


func _pace(last: Dictionary, peer: int, gap_s: float) -> bool:
	var now: int = int(now_ms.call())

	if now - int(last.get(peer, -100000)) < int(gap_s * 1000.0):
		return false

	last[peer] = now
	return true


func forget_peer(peer: int) -> void:
	_on_land.erase(peer)
	_border_said.erase(peer)
	_said_ms.erase(peer)
	_acted_ms.erase(peer)


# ------------------------------------------------------------------------------------------------ saving

func tick(real_dt: float) -> void:
	_save_in -= real_dt
	_lapse_in -= real_dt

	if _lapse_in <= 0.0:
		_lapse_in = LAPSE_CHECK_S
		_lapse_land()

	_border_in -= real_dt

	if _border_in <= 0.0:
		_border_in = BORDER_S
		_borders()

	_roof_in -= real_dt

	if _roof_in <= 0.0:
		_roof_in = ROOF_CHECK_S
		_check_halls()

	if _dirty and _save_in <= 0.0:
		save()


func save() -> void:
	_save_in = SAVE_EVERY_S

	if store_dir == "" or _unreadable or not _dirty:
		return

	_dirty = not ItemsScript._write_file(store_dir + "/" + FILE, JSON.stringify({"version": 1, "clans": clans, "names": names, "tags": tags, "next": next_n}))   # .tmp, then renamed over; a failed write is tried again


func setup(dir: String) -> void:
	store_dir = dir

	if store_dir == "":
		return

	ItemsScript.restore_missing(store_dir + "/" + FILE)
	var path: String = store_dir + "/" + FILE

	if not FileAccess.file_exists(path):
		return   # a world from before clans: no clans yet

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))

	if typeof(parsed) != TYPE_DICTIONARY or typeof(parsed.get("clans")) != TYPE_DICTIONARY:
		_unreadable = true
		push_error("clans.json could not be read; clans are not saved this run so the file is kept as it is")
		return

	load_from(parsed)


func load_from(data: Dictionary) -> void:
	clans = data.get("clans", {})
	names = data.get("names", {}) if typeof(data.get("names")) == TYPE_DICTIONARY else {}
	tags = data.get("tags", {}) if typeof(data.get("tags")) == TYPE_DICTIONARY else {}
	next_n = int(data.get("next", 1))
	_member_of.clear()
	_by_tag.clear()

	for id in clans:
		for k in ["members", "invited", "votes"]:
			if typeof(clans[id].get(k)) != TYPE_DICTIONARY:
				clans[id][k] = {}

		for member in clans[id]["members"]:
			_member_of[member] = id

		if typeof(clans[id].get("land")) == TYPE_DICTIONARY and not clans[id]["land"].has("paid_to"):
			clans[id]["land"]["paid_to"] = float(now_s.call()) + float(cfg["land_paid_days"]) * DAY_S   # land from before upkeep: the new-claim days
			_dirty = true   # saved, so a restart does not give them again

	for key in tags:
		_by_tag[str(tags[key])] = key
