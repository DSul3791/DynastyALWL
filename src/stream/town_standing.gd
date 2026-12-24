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


# --- G7 slice 4: the town on a good player's side (plan fun-stuff/G7_SLICE4_PLAN.md) ---
# The gift book lives in the town row (t.friend_gifts: character key -> {npc id: game day}), so it saves with the towns.

const GIFT_SAY := "Good, thanks to friends like you. Here, take this. For the road."
const NO_GIFT_SAY := "Good, thank you. Times are lean in town, but it is good to see you."
const GIVEN_SAY := "Still well, friend. Come and see me tomorrow."
const STINGY_SAY := "Good, good. It is good to see you, friend."


# True while this townsperson's view of the player is Friend or better, the player did a deed with this person (own points 1 or more:
# a town standing alone does not make every townsperson give), and it gave the player nothing today.
static func gift_ready(items, peer: int, npc_id: String, town: Dictionary, today: int) -> bool:
	if town.is_empty() or items.rep_town_of(npc_id) == "" or items._rep_own(peer, npc_id) < 1 or not items.rank_reached(items.rep_points(peer, npc_id), "Friend"):
		return false

	return int(town.get("friend_gifts", {}).get(items.key_of(peer), {}).get(npc_id, -1)) != today


# "How are you today?" to a Friend: one friend_gift.item a game day, paid by the town from its funds at worth_copper. The funds keep
# `keep` copper (a day of wages, as the job board's word job): below it, kind words only.
# G7 slice 6: the giver's generosity trait sets the count (generous_at or more: 2, stingy_at or less: none, kind words only).
static func gift(items, peer: int, npc_id: String, town: Dictionary, today: int, keep: int = 0, generosity: int = 50) -> String:
	if not gift_ready(items, peer, npc_id, town, today):
		return GIVEN_SAY

	var cfg: Dictionary = items._rep_cfg.get("friend_gift", {})
	var worth: int = int(cfg.get("worth_copper", 3))
	var book: Dictionary = town.get("friend_gifts", {})
	var row: Dictionary = book.get(items.key_of(peer), {})
	row[npc_id] = today
	book[items.key_of(peer)] = row
	town["friend_gifts"] = book

	var count: int = 2 if generosity >= int(items._rep_cfg.get("generous_at", 65)) else (0 if generosity <= int(items._rep_cfg.get("stingy_at", 35)) else 1)

	if count == 0:
		return STINGY_SAY

	if int(town.get("funds_copper", 0)) - worth * count < keep:
		return NO_GIFT_SAY

	town["funds_copper"] = int(town["funds_copper"]) - worth * count
	items.give_to(peer, str(cfg.get("item", "trail_bread")), count)
	return GIFT_SAY


# True when the town at the attack (a ServerTown towns row, {} outside every town) should send its guards: the player's standing
# with that town is Friend or better.
static func defends(items, peer: int, town: Dictionary) -> bool:
	return not town.is_empty() and items.rank_reached(items._rep_own(peer, "town:" + str(town.get("id", ""))), "Friend")


# The town standing reached Trusted: every player within trusted_say_m hears it, the player too.
static func trusted_say(items, peer: int, rank: String, town_name: String) -> void:
	if rank != "Trusted":
		return

	var at: Variant = items.position_of(peer)

	if at == null:
		return

	for p in items.peers_near(at, float(items._rep_cfg.get("trusted_say_m", 20.0))):
		items._say(int(p), "%s is now Trusted in %s." % [items._shown_name(peer), town_name])


# --- G7 slice 5: word gets round (plan fun-stuff/G7_SLICE5_PLAN.md) ---
# The town keeps one news row for each player (t.word: character key -> {who, good, day, told}): the latest deed, bad news of a day
# kept over good news of that day. The next townsperson the player talks to (not the one the deed was with) tells it once a game day,
# while it is at most reputation.json news_days old. Words only: nothing here changes a number.

const NEWS_GOOD := "I heard you helped %s. Good of you."
const NEWS_BAD := "I heard about you and %s. Keep the peace here."
const NEWS_TOWN := "People talk about the good work you do for the town."
const SPOUSE_GOOD := "Thank you for helping my %s."
const SPOUSE_BAD := "Stay away from my %s."


# A deed moved the player's standing (items.add_rep): `who` is the NPC id, or "town" for a deed for the town itself (job board, defence).
static func note_deed(town: Dictionary, ck: String, who: String, good: bool, day: int) -> void:
	if town.is_empty() or ck == "" or (who == "town" and not good):
		return

	var book: Dictionary = town.get("word", {})
	var row: Dictionary = book.get(ck, {})

	if not row.is_empty() and int(row.get("day", -1)) == day and not bool(row.get("good", true)) and good:
		return   # bad news travels faster: a good deed the same day does not replace it

	book[ck] = {"who": who, "good": good, "day": day, "told": int(row.get("told", -1))}
	town["word"] = book


# The news line `npc_id` adds after its greeting today, "" for none (and the row is marked told).
# G7 slice 6: told by the deed NPC's spouse (`spouse_id`, the teller's spouse), the words are personal.
static func news_line(items, town: Dictionary, peer: int, npc_id: String, day: int, spouse_id: String = "") -> String:
	if town.is_empty():
		return ""

	var row: Dictionary = town.get("word", {}).get(items.key_of(peer), {})

	if row.is_empty() or str(row["who"]) == npc_id or int(row.get("told", -1)) == day or day - int(row["day"]) > int(items._rep_cfg.get("news_days", 2)):
		return ""

	row["told"] = day

	if str(row["who"]) == "town":
		return NEWS_TOWN

	var who_name: String = str(items.npc_name.call(str(row["who"]))) if items.npc_name.is_valid() else str(row["who"])
	if spouse_id != "" and str(row["who"]) == spouse_id:
		return (SPOUSE_GOOD if bool(row["good"]) else SPOUSE_BAD) % who_name

	return (NEWS_GOOD if bool(row["good"]) else NEWS_BAD) % who_name


# --- G7 slice 6: families (plan fun-stuff/G7_SLICE6_PLAN.md) ---
# A deed with a married townsperson moves the spouse's own view by reputation.json spouse_share of the points, rounded away from 0.
# Straight to the spouse's own view (set_rep_own): never the town standing again, never on to the spouse's spouse. A good deed's share
# once a game day for each spouse (t.word_ties: character key -> {spouse id: game day}); a bad deed's every time.
static func share_deed(items, town: Dictionary, peer: int, npc_id: String, points: int, spouse_id: String, day: int) -> void:
	if town.is_empty() or spouse_id == "" or points == 0 or npc_id.begins_with("town:"):
		return

	var ck: String = items.key_of(peer)

	if points > 0:
		var ties: Dictionary = town.get("word_ties", {})
		var row: Dictionary = ties.get(ck, {})

		if int(row.get(spouse_id, -1)) == day:
			return

		row[spouse_id] = day
		ties[ck] = row
		town["word_ties"] = ties

	var share: int = int(ceil(absf(float(points)) * float(items._rep_cfg.get("spouse_share", 0.5)))) * signi(points)
	items.set_rep_own(peer, spouse_id, clampi(items._rep_own(peer, spouse_id) + share, items._rep_min(), int(items._rep_cfg.get("max_points", 30))))
	items.sync_reputation(peer)
