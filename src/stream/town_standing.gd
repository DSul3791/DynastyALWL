extends RefCounted

# A town's answer to a bad standing, and the way back (R-SOCIAL-REPUTATION, TODO.md G7 slice 3; plan fun-stuff/G7_SLICE3_PLAN.md):
# - a Hated player is refused trade by that town's people, with a line that names the way back (the town manager);
# - amends at the manager: reputation.json amends_copper for each point below the mark, summed over the town standing (mark -1)
#   and the player's own standing with each person of that town (mark -2); paying lifts each to its mark and puts the copper in the town
#   funds. The marks make every townsperson's view own + int(town x 0.5) = -2 at worst: a Stranger again, never more.
# All three take the ServerItems (items) as their first argument; nothing here is kept between calls.

const STRANGER_FLOOR := -2   # the lowest score that still reads Stranger (reputation.json ranks): amends lift an own view to here, never higher
const TOWN_MARK := -1        # the town standing's mark: int(-1 x town_share 0.5) = 0, so the town adds nothing against the player
const REFUSE_SAY := "I will not trade with you. Make amends with the town first: speak to the manager."


# What a townsperson says in place of opening the trade window: "" unless the NPC has a town and its view of the player is Hated.
static func refuse_line(items, peer: int, npc_id: String) -> String:
	if items.rep_town_of(npc_id) == "" or items.rank_of(items.rep_points(peer, npc_id)) != "Hated":
		return ""

	return REFUSE_SAY


# The standings amends would lift for `town_id`: [[key, points below its mark, the mark], ...].
static func owed(items, peer: int, town_id: String) -> Array:
	var rows: Array = []

	if town_id == "":
		return rows

	for key in (items._characters.get(items.key_of(peer), {}).get("rep", {}) as Dictionary).keys():
		var k: String = str(key)
		var ours: bool = k == "town:" + town_id or (not k.contains(":") and items.rep_town_of(k) == town_id)
		var v: int = items._rep_own(peer, k) if ours else 0
		var mark: int = TOWN_MARK if k.begins_with("town:") else STRANGER_FLOOR

		if v < mark:
			rows.append([k, mark - v, mark])

	return rows


# The copper amends cost now (0 when nothing is owed).
static func price(items, peer: int, town_id: String) -> int:
	var points: int = 0

	for row in owed(items, peer, town_id):
		points += int(row[1])

	return points * int(items._rep_cfg.get("amends_copper", 3))


# what "quote": the manager names the price, nothing changes. what "pay": pays the amends for `town` (a ServerTown towns row) from the
# purse, all or nothing. Returns what the manager says.
static func amends(items, peer: int, town: Dictionary, what: String = "pay") -> String:
	var town_id: String = str(town.get("id", ""))
	var cost: int = price(items, peer, town_id)

	if cost <= 0:
		return "You owe the town nothing."

	if what == "quote":
		return "Amends cost %d copper. Pay now?" % cost

	if not items.take_coins(peer, cost):
		return "Amends cost %d copper. Come back when you have it." % cost

	for row in owed(items, peer, town_id):
		items.set_rep_own(peer, str(row[0]), int(row[2]))

	town["funds_copper"] = int(town.get("funds_copper", 0)) + cost
	items.sync_reputation(peer)
	return "The town accepts your amends: %d copper. Start again, and keep the peace." % cost
