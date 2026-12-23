extends RefCounted

# Free time by traits, R0 (Dave 22 Dec 2026: "for now they just find empty seats at the in and sit down. in the future this will be
# controlled more by ai"). No model: rules from data/npcs/free_time.json. pick() chooses where an off-shift staff member spends a block
# (the inn or the town fire) from his traits; inn_seat() gives him a free inn seat, near the people he likes, away from people if he is
# shy. Picks and seat claims live only in memory: the pick is steady (seeded), so a restart picks the same.

const RULES_PATH := "res://data/npcs/free_time.json"

var host                          # ServerTown: staff (npc id -> record with "traits")
var rules: Dictionary = {}
var now_ms: Callable = func() -> int: return Time.get_ticks_msec()

var _picks: Dictionary = {}       # npc id -> [block, place]
var _claims: Dictionary = {}      # "town|seat" -> [npc id, msec of the last refresh]
var _seat_of: Dictionary = {}     # npc id -> "town|seat" he holds


func _init(town_host = null) -> void:
	host = town_host
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(RULES_PATH))
	rules = parsed if typeof(parsed) == TYPE_DICTIONARY else {}


# Where `rec` spends this block: one of `places` (the inn only once it stands). The same block always gives the same place.
func pick(rec: Dictionary, block: String, places: Array) -> String:
	var id: String = str(rec.get("id", ""))
	var held: Array = _picks.get(id, [])

	if held.size() == 2 and str(held[0]) == block and places.has(held[1]):
		return str(held[1])

	var best: String = str(places[0]) if not places.is_empty() else ""
	var best_score: float = -INF

	for p in places:
		var s: float = score(rec, block, str(p))

		if s > best_score:
			best_score = s
			best = str(p)

	_picks[id] = [block, best]

	if best != "inn":
		release(id)

	return best


func score(rec: Dictionary, block: String, place: String) -> float:
	var row: Dictionary = rules.get("places", {}).get(place, {})
	var traits: Dictionary = rec.get("traits", {})
	var s: float = float(row.get("base", 0.0))

	for t in row.get("weights", {}):
		s += float(row["weights"][t]) * (float(traits.get(t, 50)) - 50.0)

	var jitter: float = float(rules.get("jitter", 0.0))
	return s + (float(posmod(hash([str(rec.get("id", "")), block, place]), 2001)) / 1000.0 - 1.0) * jitter


# How much two people like each other: 100 less the mean gap over the traits both have (100 = the same person).
static func liking(a: Dictionary, b: Dictionary) -> float:
	var gap: float = 0.0
	var n: int = 0

	for t in a:
		if b.has(t):
			gap += absf(float(a[t]) - float(b[t]))
			n += 1

	return 100.0 - gap / float(n) if n > 0 else 50.0


# A free inn seat for `rec` in town `town_id` (index 0 .. seats - 1, four a table), kept while he refreshes it; -1 when all are taken.
func inn_seat(town_id: String, rec: Dictionary, seats: int) -> int:
	var id: String = str(rec.get("id", ""))
	var now: int = int(now_ms.call())
	var mine: String = str(_seat_of.get(id, ""))

	if mine.begins_with(town_id + "|") and _holder(mine, now) == id:
		_claims[mine] = [id, now]
		return int(mine.get_slice("|", 1))

	release(id)
	var seat_rules: Dictionary = rules.get("seat", {})
	var traits: Dictionary = rec.get("traits", {})
	var shy: float = (float(traits.get("sociability", 50)) - 50.0) / 50.0
	var best: int = -1
	var best_score: float = -INF

	for table in ceili(float(seats) / 4.0):
		var table_score: float = 0.0
		var open_seat: int = -1

		for k in 4:
			var seat: int = table * 4 + k

			if seat >= seats:
				break

			var who: String = _holder("%s|%d" % [town_id, seat], now)

			if who == "":
				open_seat = seat if open_seat < 0 else open_seat
				continue

			var other: Dictionary = host.staff.get(who, {}) if host != null else {}
			table_score += shy * float(seat_rules.get("per_person", 2.0))
			table_score += float(seat_rules.get("friend", 3.0)) * (liking(traits, other.get("traits", {})) - float(seat_rules.get("liking_mid", 80.0))) / float(seat_rules.get("liking_span", 10.0))

		if open_seat >= 0 and table_score > best_score:
			best_score = table_score
			best = open_seat

	if best >= 0:
		var key: String = "%s|%d" % [town_id, best]
		_claims[key] = [id, now]
		_seat_of[id] = key

	return best


func release(id: String) -> void:
	var key: String = str(_seat_of.get(id, ""))

	if key != "" and _claims.has(key) and str(_claims[key][0]) == id:
		_claims.erase(key)

	_seat_of.erase(id)


# Who holds a seat now ("" = free): a claim not refreshed for claim_ms is free again (its NPC went dormant, left or was let go).
func _holder(key: String, now: int) -> String:
	var c: Array = _claims.get(key, [])

	if c.size() != 2 or now - int(c[1]) > int(rules.get("claim_ms", 10000)):
		return ""

	return str(c[0])
