extends RefCounted

# The Clan map on the wall (QA #211, Dave 24 Dec 2026, R-MAP-CLAN-WALL; plan /mnt/project-files/design/CLAN_MAP_PLAN.md). A frame hung with
# the hammer (structures.json clan_map). E on it opens its page in the talk window ("clanmap:<world item id>"): a member of the owner's clan, or
# the owner, adds their whole map to the wall map (1 Charcoal) or copies the wall map into their map book as a page. Anyone else is told whose
# it is. The one clan exception to R-MAP-BARK-SHARE: in person, at the frame. The map records are server_map.gd's (wall_add, wall_copy).

const PREFIX := "clanmap:"
const NEAR_M := 4.0          # as the town job board: in reach of the frame
const FORGET_M := 35.0       # past this the server forgets what it sent a player (wall_map_view.gd forgets the wall map at 40 m)
const VIEW_M := 25.0         # slice 2: a player this near the frame is sent its wall map (the picture on the sheet; plan: within 25 m)
const PACE_MSEC := 300       # one press at a time
const ADD := "Add my map (1 Charcoal)"
const COPY := "Copy the clan map"
const LOOK := "Look closely"   # slice 2: the Map page opens on the wall map, read only (anyone may look; the picture hangs in plain sight)
const LEAVE := "Leave"

var map                      # ServerMap
var frame_of: Callable       # (world item id) -> {"pos": Vector3, "owner": character key} of a Clan map that hangs there, {} for anything else
var key_of: Callable         # (peer) -> character key, "" when not in the game
var position_of: Callable    # (peer) -> Vector3 or null
var same_side: Callable      # (owner key, key) -> true for the owner and the owner's clan mates (server_items._same_side)
var clan_name: Callable      # (key) -> the name of the clan that key is in, "" for none
var take_charcoal: Callable  # (peer) -> true when one Charcoal was taken from the pack
var send_say: Callable       # (peer, page id, name, text, voice, choices PackedStringArray, ends)
var open_view: Callable      # (peer, world item id, title) -> the player's Map page opens on this wall map (net.map_wall_open)
var _last: Dictionary = {}   # peer -> msec of its last press


# A press on the frame's page: choice -1 opens it, else the index of a choice on the line last shown.
func talk(peer: int, page_id: String, choice: int) -> void:
	var now: int = Time.get_ticks_msec()

	if now - int(_last.get(peer, -100000)) < PACE_MSEC:
		return

	_last[peer] = now
	var id: int = int(page_id.substr(PREFIX.length())) if page_id.substr(PREFIX.length()).is_valid_int() else -1
	var frame: Dictionary = frame_of.call(id) if frame_of.is_valid() and id >= 0 else {}
	var key: String = str(key_of.call(peer)) if key_of.is_valid() else ""
	var at: Variant = position_of.call(peer) if position_of.is_valid() else null

	if frame.is_empty() or key == "" or at == null or (at as Vector3).distance_to(frame["pos"]) > NEAR_M:
		return

	var owner: String = str(frame.get("owner", ""))
	var ours: bool = owner == "" or owner == key or (same_side.is_valid() and bool(same_side.call(owner, key)))
	var clan: String = str(clan_name.call(owner)) if clan_name.is_valid() and owner != "" else ""
	var title: String = "The %s clan map" % clan if clan != "" else "Clan map"

	if choice < 0:
		_show(peer, page_id, title, ours, "")
		return

	var picked: String = _choices(ours)[choice] if choice < _choices(ours).size() else LEAVE

	if picked == LOOK:
		if open_view.is_valid():
			open_view.call(peer, id, title)

		_end(peer, page_id, title)
		return

	if picked == LEAVE:
		_end(peer, page_id, title)
		return

	if picked == ADD:
		if not map.has_ground(key):
			_show(peer, page_id, title, ours, "You have not mapped any ground yet. Walk some land first.")
		elif not take_charcoal.is_valid() or not bool(take_charcoal.call(peer)):
			_show(peer, page_id, title, ours, "You need a piece of Charcoal in your pack to draw on the clan map.")
		else:
			map.wall_add(key, id)
			_show(peer, page_id, title, ours, "You draw your map onto the clan map in charcoal.")

		return

	var by: String = "the %s clan" % clan if clan != "" else "the clan map"
	var why: String = map.wall_copy(peer, key, id, by)
	_show(peer, page_id, title, ours, why if why != "" else "You copy the clan map into your map book. It is a page now (M, then the arrow keys); Merge joins it to your own map.")


func _show(peer: int, page_id: String, title: String, ours: bool, said: String) -> void:
	var text: String = said

	if text == "":
		text = "Members add the land they have walked, and copy the whole map into their map book." if ours else "This map belongs to its clan. Only its members may add to it or copy it."

	if send_say.is_valid():
		send_say.call(peer, page_id, title, text, "", PackedStringArray(_choices(ours)), false)


static func _choices(ours: bool) -> Array:
	return [ADD, COPY, LOOK, LEAVE] if ours else [LOOK, LEAVE]


func _end(peer: int, page_id: String, title: String) -> void:
	if send_say.is_valid():
		send_say.call(peer, page_id, title, "", "", PackedStringArray(), true)


func peer_left(peer: int) -> void:
	_last.erase(peer)
