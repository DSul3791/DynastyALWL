extends RefCounted
# NPC families (plan /mnt/project-files/design/NPC_FAMILIES_PLAN.md v5). Slice H1 (Dave 20 Dec 2026: "workers save their pocket money.
# With enough savings a worker can buy a house"; a birth trait, Enterprising, sets how likely):
# - Each staff record gets `enterprising` (0..100) and `family_name` on first use, each from its own seed (hash of id, founding time and
#   key), so an old save gets the same values on every load and ServerTown._hire keeps its roll order.
# - pay_day(t), once a pay day after the wage loop and before the tool and shop step: a house still owed whose owner (ids[0]) holds the
#   owed sum in the purse is paid off on a roll of enterprising / 100. The town funds take the copper; the log and t.news say so. Winter
#   savings W1 (coordinator 30 Dec 2026): not when the payoff would leave the payers short of their winter need (_keeps_winter).
# - saving(t, rec): a worker or miner with enterprising save_from or more who owns (ids[0]) a house still owed keeps his copper (no shop walk),
#   unless he lacks a main tool for his work.
# - t.news: town news lines {day, text}, news_days game days each; the job board's Notices show the newest news_max (town_board.gd).
# Slice H2 (plan 5.2, 5.3; coordinator yes 22 Dec 2026): couples. Each record gets `sex` (a moved-in vendor's from family.json vendor_sex).
# At each pay day each single with stay_days in the town takes one best match (score, plan 5.2); the pair rolls once; a wedding goes in
# t.couples, the log and t.news, and the wedding move puts the couple in one house (or at the inn). The house rule (ServerTown._houses_step)
# gives an empty built house first, then a new house to the senior couple, then the senior single; a married innkeeper gets a house too.
# Couples pay a house off together (both purses, the higher enterprising).
# Slice F1 (plan /mnt/project-files/design/F1_NPC_AGES_PLAN.md; coordinator yes 23 Dec 2026): ages. Each record (not a moved-in vendor)
# gets `born_day` (game day) from its hire day, an age at hire of age_at_hire years and a day in the year, from its own seed, so an old save
# gets the same age. stage() names it (family.json stages). tag() puts "Full Name, 27, young adult" in the NPC's said_name: the talk
# window header (server_dialogue.gd _say). Each pay day refreshes it, and t.news tells a stage change or a round age (age_news_every).
# Slice F2 (plan /mnt/project-files/design/F2_HOUSES_AND_BIRTHS_PLAN.md; coordinator yes 23 Dec 2026): houses and births. Each house records
# its plan (homes[w].plan: "old" for a house laid before F2, 2 beds; else the family plan, adult_beds then child beds). day_step (from
# pay_day, catching up each game day since the last) brings births due, rolls conception for each couple that passes every gate, and
# charges child food (a yard food item, else child_food_copper from the larger parent purse to the town kitchen). A household deep in debt
# is in relief: its mortgage pauses and the funds above the buy reserve feed its children; nobody starves, and relief stops births.
# Children are t.people records (no wage, no NPC until F4) and count as residents (town_growth.gd).
# Slice F3 (plan /mnt/project-files/design/F3_FAMILY_TALK_GIFTS_PLAN.md; coordinator yes 23 Dec 2026): "Your family?" in each staff talk
# (effect(peer, npc id, "talk"): family_line), "Give a gift" (effect "gift": the first food in the pack, by the feast rule, within gift_days
# of the NPC's wedding or a child's birth; gift_min copper of value gives rep_a_gift with the NPC once per character and event; the food goes
# to the town larder), and one report line a household.
# Data: data/npcs/family.json. Numbers are the thread's picks, open to Dave.

const DATA := "res://data/npcs/family.json"

var _host: WeakRef   # ServerTown holds this helper: a weak link back, so the two never keep each other alive
var town:   # ServerTown
	get:
		return _host.get_ref()
var cfg: Dictionary = {}


func _init(host) -> void:
	_host = weakref(host)
	var f: FileAccess = FileAccess.open(DATA, FileAccess.READ)

	if f != null:
		var got = JSON.parse_string(f.get_as_text())
		cfg = got if got is Dictionary else {}


# A value that never changes for this record: its own generator, seeded by the record id, the town's founding time and the key.
static func _rng(t: Dictionary, id: String, key: String) -> RandomNumberGenerator:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([id, int(t.get("founded_unix", 0)), key])
	return rng


# The family fields a staff record lacks (new hires and old saves alike), filled once.
func fill(t: Dictionary, rec: Dictionary) -> void:
	var id: String = str(rec.get("id", ""))

	if not rec.has("enterprising"):   # two dice, most near the middle, as the other traits (ServerTown._rolled)
		var rng: RandomNumberGenerator = _rng(t, id, "enterprising")
		rec["enterprising"] = clampi(int(round((rng.randf_range(0.0, 100.0) + rng.randf_range(0.0, 100.0)) * 0.5)), 0, 100)   # luck-exempt: an NPC's birth trait, no player roll

	if not rec.has("sex"):   # H2: a moved-in vendor has no body; family.json vendor_sex names each one's sex
		rec["sex"] = str(cfg.get("vendor_sex", {}).get(id, "m")) if rec.has("vendor") else ("f" if rec.has("body") else "m")

	if not rec.has("family_name"):
		var names: Array = cfg.get("family_names", ["Smith"])
		rec["family_name"] = str(names[_rng(t, id, "family_name").randi() % names.size()])   # luck-exempt: an NPC's name, no player roll

	if not rec.has("fertile_to") and str(rec.get("sex", "")) == "f" and not rec.has("vendor"):   # F2: births end at 45 to 55
		var span2: Array = cfg.get("fertile_to", [45, 55])
		rec["fertile_to"] = _rng(t, id, "fertile_to").randi_range(int(span2[0]), int(span2[1]))   # luck-exempt: an NPC's body, no player roll

	if not rec.has("born_day") and not rec.has("vendor"):   # F1: a moved-in vendor keeps the caravan rule (no age)
		var span: Array = cfg.get("age_at_hire", [20, 30])
		var rng: RandomNumberGenerator = _rng(t, id, "age")
		var years: int = rng.randi_range(int(span[0]), int(span[1]))   # luck-exempt: an NPC's age, no player roll
		rec["born_day"] = town._day(float(rec.get("hired_s", town._now()))) - years * YEAR_DAYS - rng.randi_range(0, YEAR_DAYS - 1)   # luck-exempt: as above
		rec["age_said"] = age(rec)   # a new hire or an old save: no news for the age it already has


# --- Slice F1: ages (plan F1_NPC_AGES_PLAN.md). ---

const YEAR_DAYS := 365   # 1 game year (Design_Ideas_Approved.md "Aging and lifespan")


# Whole years today; -1 for a record with no age (a moved-in vendor).
func age(rec: Dictionary) -> int:
	if not rec.has("born_day"):
		return -1

	return maxi(floori(float(town._day(town._now()) - int(rec["born_day"])) / YEAR_DAYS), 0)


# The stage name of an age: the first family.json stages row whose limit is above it.
func stage(years: int) -> String:
	for row in _stages():
		if years < int(row[0]):
			return str(row[1])

	return "elder"


func _stages() -> Array:
	return cfg.get("stages", [[18, "child"], [30, "young adult"], [50, "adult"], [999, "elder"]])


# The talk window header: "Bryn Miller, 27, young adult" (a vendor: the full name only).
func said_name(t: Dictionary, rec: Dictionary) -> String:
	fill(t, rec)
	var years: int = age(rec)
	return full_name(rec) if years < 0 else "%s, %d, %s" % [full_name(rec), years, stage(years)]


# Sets the NPC's said_name (not a moved-in vendor: it keeps its own name) (server_dialogue.gd _say sends it as the speaker). ServerTown calls this as it adds the NPC; pay days refresh it.
func tag(t: Dictionary, rec: Dictionary) -> void:
	var npcs = town.npcs

	if not t.is_empty() and not rec.has("vendor") and npcs != null and npcs.npcs.has(str(rec.get("id", ""))):
		npcs.npcs[str(rec["id"])]["said_name"] = said_name(t, rec)


# Once a pay day: each resident's header, and a news line at a stage change or a round age (each age told once).
func ages_day(t: Dictionary) -> void:
	for id in _residents(t):
		var rec: Dictionary = resident(t, str(id))

		if rec.is_empty():
			continue

		fill(t, rec)
		tag(t, rec)
		var years: int = age(rec)

		if years < 0:
			continue

		if not rec.has("age_said"):   # a record that came with its own born_day (F2 births): from now on
			rec["age_said"] = years

		if years <= int(rec["age_said"]):
			continue

		var said: int = int(rec.get("age_said", years))
		rec["age_said"] = years
		var every: int = int(cfg.get("age_news_every", 10))

		if stage(years) != stage(said):
			add_news(t, "%s turns %d. %s is %s now." % [full_name(rec), years, "She" if town._sex(rec) == "f" else "He", _a(stage(years))])
		elif every > 0 and years % every == 0:
			add_news(t, "%s turns %d." % [full_name(rec), years])


func _residents(t: Dictionary) -> Array:
	return (t.get("staff", []) as Array) + (t.get("people", {}) as Dictionary).keys()


static func _a(what: String) -> String:
	return ("an " if "aeiou".contains(what.left(1)) else "a ") + what


# The admin town report's line: how many residents at each stage, and the oldest.
func ages_said(t: Dictionary) -> String:
	var counts: Dictionary = {}
	var oldest: Dictionary = {}

	for id in _residents(t):
		var rec: Dictionary = resident(t, str(id))

		if rec.is_empty():
			continue

		fill(t, rec)
		var years: int = age(rec)

		if years < 0:
			continue

		counts[stage(years)] = int(counts.get(stage(years), 0)) + 1

		if oldest.is_empty() or years > age(oldest):
			oldest = rec

	if counts.is_empty():
		return ""

	var parts: Array = []

	for row in _stages():
		if counts.has(str(row[1])):
			parts.append("%d %s" % [int(counts[str(row[1])]), str(row[1])])

	return "\nAges: %s (oldest %s, %d)." % [", ".join(parts), full_name(oldest), age(oldest)]


func full_name(rec: Dictionary) -> String:
	var fam: String = str(rec.get("family_name", ""))
	return str(rec.get("name", "")) if fam == "" else "%s %s" % [str(rec.get("name", "")), fam]


# Once a pay day (ServerTown's pay loop, after the wages, before the tool and shop step): old news goes, singles may marry (H2), then each
# house still owed whose payer can pay it all may be paid off. The payer is the owner (ids[0]), with the spouse when the spouse lives there.
func pay_day(t: Dictionary) -> void:
	var today: int = town._day(town._now())
	_trim_news(t, today)
	ages_day(t)
	day_step(t, today)
	match_day(t, today)
	var homes: Dictionary = t.get("homes", {})

	for w in homes:
		var hh: Dictionary = homes[w]
		var payers: Array = _payers(t, hh)

		if int(hh.get("owed", 0)) <= 0 or payers.is_empty() or str(t.get(w, {}).get("state", "")) != "built":
			continue

		var owed: int = int(hh["owed"])
		var purse: int = 0
		var ent: int = 0

		for rec in payers:
			fill(t, rec)
			purse += maxi(int(rec.get("purse", 0)), 0)   # a purse in debt pays nothing
			ent = maxi(ent, int(rec["enterprising"]))

		if purse < owed:
			continue

		if not _keeps_winter(t, w, payers, owed):
			continue   # winter savings W1 (coordinator 30 Dec 2026 22:29Z: savings first): no early payoff that leaves a payer short of his winter need

		if _rng(t, str(payers[0]["id"]), "payoff_%d" % today).randf() * 100.0 >= float(ent):   # luck-exempt: an NPC's choice, no player roll
			continue

		payers.sort_custom(func(a, b): return int(a.get("purse", 0)) > int(b.get("purse", 0)))   # the larger purse first
		var left: int = owed

		for rec in payers:
			var take: int = clampi(int(rec.get("purse", 0)), 0, left)   # gate review H2: a negative purse takes no copper
			rec["purse"] = int(rec.get("purse", 0)) - take
			left -= take

		t["funds_copper"] = int(t.get("funds_copper", 0)) + owed
		hh["owed"] = 0
		var line: String = _paid_line(t, hh)
		town._log(t, "%s (%d copper)" % [line, owed])
		add_news(t, line + ".")
		town._dirty = true


# Who pays house hh off: its owner (ids[0]), and the owner's spouse when the spouse lives there too.
func _payers(t: Dictionary, hh: Dictionary) -> Array:
	var ids: Array = hh.get("ids", [])
	var owner: Dictionary = resident(t, str(ids[0])) if not ids.is_empty() else {}

	if owner.is_empty():
		return []

	var mate: String = spouse_of(t, str(owner["id"]))
	return [owner, resident(t, mate)] if mate != "" and ids.has(mate) and not resident(t, mate).is_empty() else [owner]


func _paid_line(t: Dictionary, hh: Dictionary) -> String:
	var payers: Array = _payers(t, hh)

	if payers.size() == 2:
		return "%s and %s paid off their house" % [full_name(payers[0]), full_name(payers[1])]

	return "%s paid off %s house" % [full_name(payers[0]), "her" if town._sex(payers[0]) == "f" else "his"]


# True when this worker keeps his copper today instead of the shop walk: he is enterprising, his house is still owed, and he has every
# main tool his work needs (a missing tool is always bought).
func saving(t: Dictionary, rec: Dictionary) -> bool:
	fill(t, rec)

	if int(rec["enterprising"]) < int(cfg.get("save_from", 70)):
		return false

	var owes: bool = false

	for w in t.get("homes", {}):
		var hh: Dictionary = t["homes"][w]

		if int(hh.get("owed", 0)) > 0 and _payers(t, hh).any(func(p): return str(p.get("id", "")) == str(rec.get("id", ""))):   # a payer only: pay_day takes the payers' purses
			owes = true
			break

	if not owes:
		return false

	for cls in town._role_classes(str(rec.get("role", ""))):
		if town.tools_of(rec, str(cls)) <= 0:
			return false

	return true


# Winter savings W1: true when each payer still holds his own winter need after paying `owed` off (the need then has no mortgage; the
# payoff split as pay_day splits it, the larger purse first). True when winter savings are off.
func _keeps_winter(t: Dictionary, w: String, payers: Array, owed: int) -> bool:
	var ws = preload("res://src/stream/town_winter_save.gd")

	if not ws.on(town):
		return true

	var hh: Dictionary = t["homes"][w]
	var was: int = int(hh.get("owed", 0))
	hh["owed"] = 0   # the need as it will be: no mortgage left
	var order: Array = payers.duplicate()
	order.sort_custom(func(a, b): return int(a.get("purse", 0)) > int(b.get("purse", 0)))
	var left: int = owed
	var ok: bool = true

	for rec in order:
		var take: int = clampi(int(rec.get("purse", 0)), 0, left)
		left -= take

		if ws.money(rec) - take < ws.need(town, t, rec):
			ok = false

	hh["owed"] = was
	return ok


# A house paid off by its daily mortgage (ServerTown._pay_inn) gets the same news line as one paid off early.
func paid_by_days(t: Dictionary, hh: Dictionary) -> void:
	if not _payers(t, hh).is_empty():
		for rec in _payers(t, hh):
			fill(t, rec)

		add_news(t, _paid_line(t, hh) + ".")


func add_news(t: Dictionary, text: String) -> void:
	if not t.has("news"):
		t["news"] = []

	(t["news"] as Array).append({"day": town._day(town._now()), "text": text})


# The news lines for the board's Notices, newest first: at most news_max, none older than news_days.
func news_lines(t: Dictionary) -> Array:
	var out: Array = []
	var news: Array = t.get("news", [])
	var today: int = town._day(town._now())

	for k in range(news.size() - 1, -1, -1):
		if out.size() >= int(cfg.get("news_max", 8)):
			break

		if today - int(news[k].get("day", 0)) < int(cfg.get("news_days", 168)):
			out.append(str(news[k].get("text", "")))

	return out


func _trim_news(t: Dictionary, today: int) -> void:
	if t.has("news"):
		t["news"] = (t["news"] as Array).filter(func(n): return today - int(n.get("day", 0)) < int(cfg.get("news_days", 168)))


# --- Slice H2: couples (plan 5.2) and the wedding move and house order (plan 5.3). ---

# A staff record, or (from F2) a town person (t.people). All family, house and bed code finds a resident here.
func resident(t: Dictionary, id: String) -> Dictionary:
	var rec: Dictionary = town.staff.get(id, {})
	return rec if not rec.is_empty() else t.get("people", {}).get(id, {})


# The spouse's id, or "".
func spouse_of(t: Dictionary, id: String) -> String:
	for cid in t.get("couples", {}):
		var ids: Array = t["couples"][cid].get("ids", [])

		if ids.has(id):
			return str(ids[1]) if str(ids[0]) == id else str(ids[0])

	return ""


func married(t: Dictionary, id: String) -> bool:
	return spouse_of(t, id) != ""


# Parent and child, or two with a parent in common (people get parents in F2; before that no one is kin).
func kin(a: Dictionary, b: Dictionary) -> bool:
	var pa: Array = a.get("parents", [])
	var pb: Array = b.get("parents", [])
	return pa.has(str(b.get("id", ""))) or pb.has(str(a.get("id", ""))) or pa.any(func(p): return pb.has(p))


# The house a resident lives in (built or not), or "".
func house_of(t: Dictionary, id: String) -> String:
	for w in t.get("homes", {}):
		if (t["homes"][w].get("ids", []) as Array).has(id):
			return str(w)

	return ""


# Plan 5.2: 100 - the sociability gap + bonus (same house, both at the inn, or the same work) + (the average compassion - 50).
func score(t: Dictionary, a: Dictionary, b: Dictionary) -> int:
	var ta: Dictionary = a.get("traits", {})
	var tb: Dictionary = b.get("traits", {})
	var sc: int = 100 - absi(int(ta.get("sociability", 50)) - int(tb.get("sociability", 50)))
	sc += floori((int(ta.get("compassion", 50)) + int(tb.get("compassion", 50))) / 2.0) - 50

	if near(t, a, b):
		sc += int(cfg.get("near_bonus", 20))

	return sc


# Plan 5.2: two who can match live together (one house, or both at the inn) or do the same work (the same role).
func near(t: Dictionary, a: Dictionary, b: Dictionary) -> bool:
	return house_of(t, str(a["id"])) == house_of(t, str(b["id"])) or str(a.get("role", "")) == str(b.get("role", ""))   # "" == "": both at the inn


# Once a pay day: each single with stay_days in the town takes one best match; each pair rolls once (by the lower id).
func match_day(t: Dictionary, today: int) -> void:
	var singles: Array = []

	for sid in t.get("staff", []):
		var rec: Dictionary = town.staff.get(str(sid), {})

		if rec.is_empty():
			continue

		fill(t, rec)   # every record gets sex and the family fields, vendors and new hires too

		if rec.has("vendor") or married(t, str(sid)):   # a moved-in vendor keeps the caravan rule: no marriage
			continue

		if town._now() - float(rec.get("hired_s", 0.0)) < float(cfg.get("stay_days", 7)) * 86400.0:
			continue

		singles.append(rec)

	var pairs: Dictionary = {}   # "lo|hi" -> score

	for a in singles:
		var same: bool = _rng(t, str(a["id"]), "same_%d" % today).randf() < float(cfg.get("same_sex", 0.1))   # luck-exempt: an NPC's choice, no player roll
		var best: Dictionary = {}
		var best_sc: int = -1

		for b in singles:
			if str(b["id"]) == str(a["id"]) or kin(a, b) or not near(t, a, b) or ((str(a["sex"]) == str(b["sex"])) and not same):
				continue

			var sc: int = score(t, a, b)

			if sc > best_sc:
				best = b
				best_sc = sc

		if not best.is_empty() and best_sc >= int(cfg.get("match_from", 50)):
			var two: Array = [str(a["id"]), str(best["id"])]
			two.sort()   # the lower id rolls
			pairs["%s|%s" % two] = best_sc

	var keys: Array = pairs.keys()
	keys.sort()
	var wed: Dictionary = {}

	for key in keys:
		var ids: PackedStringArray = str(key).split("|")

		if wed.has(ids[0]) or wed.has(ids[1]):
			continue

		var chance: float = float(int(pairs[key]) - int(cfg.get("match_from", 50))) / float(cfg.get("chance_div", 500))

		if _rng(t, ids[0], "wed_%s_%d" % [ids[1], today]).randf() < chance:   # luck-exempt: an NPC's choice, no player roll
			wed[ids[0]] = true
			wed[ids[1]] = true
			wedding(t, ids[0], ids[1])


# The wedding: the couple record, the log and news line, then the wedding move.
func wedding(t: Dictionary, a_id: String, b_id: String) -> void:
	var a: Dictionary = resident(t, a_id)
	var b: Dictionary = resident(t, b_id)
	fill(t, a)
	fill(t, b)

	if not t.has("couples"):
		t["couples"] = {}

	var cid: String = "c_%s_%s" % [a_id, b_id]
	var warm: int = int(a.get("traits", {}).get("compassion", 50)) + int(a.get("traits", {}).get("sociability", 50)) \
		+ int(b.get("traits", {}).get("compassion", 50)) + int(b.get("traits", {}).get("sociability", 50))
	var wants: int = mini(_rng(t, cid, "wants").randi_range(0, 2) + (1 if warm >= 4 * int(cfg.get("warm_from", 60)) else 0), 2)   # luck-exempt: an NPC's wish, no player roll
	t["couples"][cid] = {"ids": [a_id, b_id], "wed_day": town._day(town._now()), "wants": wants}
	var line: String = "%s and %s marry" % [full_name(a), full_name(b)]
	town._log(t, line)
	add_news(t, line + ".")
	_wedding_move(t, a_id, b_id)
	town._dirty = true


# Plan 5.3: the spouse moves into the partner's house when it has a free bed (the senior spouse's house first). A house left empty returns to
# the town with its owed sum (the paid part is not paid back). No house with a free bed: the couple goes to the inn until the house rule
# gives them one. Old housemates who marry each other stay where they are.
func _wedding_move(t: Dictionary, a_id: String, b_id: String) -> void:
	var ha: String = house_of(t, a_id)

	if ha != "" and ha == house_of(t, b_id):
		return

	var order: Array = [a_id, b_id]

	if float(resident(t, b_id).get("hired_s", 0.0)) < float(resident(t, a_id).get("hired_s", 0.0)):
		order = [b_id, a_id]

	var host: String = ""
	var built: Array = order.filter(func(id): return str(t.get(house_of(t, id), {}).get("state", "")) == "built")
	order = built + order.filter(func(id): return not built.has(id))   # a standing house first (the junior's built house beats the senior's site)

	for id in order:
		var w: String = house_of(t, id)

		if w != "" and adults_in(t, w) < beds():
			host = id
			break

	if host != "":
		var mover: String = b_id if host == a_id else a_id
		_leave(t, mover)
		(t["homes"][house_of(t, host)]["ids"] as Array).append(mover)
		town._log(t, "%s moves into %s's house" % [str(resident(t, mover).get("name", "")), str(resident(t, host).get("name", ""))])
	else:
		_leave(t, a_id)
		_leave(t, b_id)

	town._home_maps.erase(str(t.get("id", "")))


# The resident leaves the house; a housemate who stays keeps it (and owns it when the leaver owned it).
func _leave(t: Dictionary, id: String) -> void:
	var w: String = house_of(t, id)

	if w != "":
		(t["homes"][w]["ids"] as Array).erase(id)
		town._home_maps.erase(str(t.get("id", "")))


# The adults' beds in a house (the plan's beds; 2 if the plan gives none).
func beds() -> int:
	return int(cfg.get("adult_beds", 2))   # F2: a house's first beds are the adults'; a family house has child beds after them


# Whether the house rule skips this resident: a skip role (the innkeeper sleeps at the inn), unless married (plan 5.3).
func skips_house(t: Dictionary, rec: Dictionary) -> bool:
	return (town.cfg.get("houses", {}).get("skip_roles", []) as Array).has(str(rec.get("role", ""))) and not married(t, str(rec.get("id", "")))


# Plan 5.3 house order: the most senior couple with no house (both homeless), else the most senior homeless single. homeless: the records
# with no house, most senior first. A married resident whose spouse has a house waits (the wedding move placed them).
func next_household(t: Dictionary, homeless: Array) -> Array:
	var ids: Array = homeless.map(func(r): return str(r.get("id", "")))

	for rec in homeless:
		var mate: String = spouse_of(t, str(rec["id"]))

		if mate != "" and ids.has(mate):
			return [str(rec["id"]), mate]

	for rec in homeless:
		if not married(t, str(rec["id"])):
			return [str(rec["id"])]

	return []


# Plan 5.3: an empty built house goes to the next household before a new house is laid. True when one moved in.
func take_empty(t: Dictionary, homeless: Array) -> bool:
	for w in t.get("homes", {}):
		if (t["homes"][w].get("ids", []) as Array).is_empty() and str(t.get(w, {}).get("state", "")) == "built":
			var hh: Array = next_household(t, homeless)

			if hh.is_empty():
				return false

			t["homes"][w]["ids"] = hh
			town._home_maps.erase(str(t.get("id", "")))
			var owed: int = int(t["homes"][w].get("owed", 0))
			town._log(t, "%s %s into an empty house%s" % [" and ".join(PackedStringArray(hh.map(func(i): return str(resident(t, i).get("name", ""))))), "move" if hh.size() > 1 else "moves",
				", on a town mortgage of %d copper" % owed if owed > 0 else ", paid off"])
			town._dirty = true
			return true

	return false


# --- Slice F2: houses and births (plan F2_HOUSES_AND_BIRTHS_PLAN.md). ---

# Adults (staff) living in house w; children (t.people) not counted.
func adults_in(t: Dictionary, w: String) -> int:
	return (t.get("homes", {}).get(w, {}).get("ids", []) as Array).filter(func(id): return town.staff.has(str(id))).size()


# Each house's plan, once: at the town's first F2 day a house already laid keeps the old plan (2 beds); every other house, and every house
# made later, is a family house (gate review F2: a house laid and levelled between two pay days is new, not old).
func homes_fill(t: Dictionary) -> void:
	var first: bool = not t.has("family_day")

	for w in t.get("homes", {}):
		var hh: Dictionary = t["homes"][w]

		if not hh.has("plan"):
			hh["plan"] = "old" if first and not str(t.get(w, {}).get("state", "site")) in ["", "site"] else "family"


# The plan file of house w (ServerTown._home_bed reads its beds).
func plan_path(t: Dictionary, w: String) -> String:
	var hc: Dictionary = town.cfg.get("houses", {})

	if str(t.get("homes", {}).get(w, {}).get("plan", "family")) == "old" and hc.has("plan_old"):
		return str(hc["plan_old"])

	return str(hc.get("works", {}).get("plan", ""))


func house_beds(t: Dictionary, w: String) -> int:
	return maxi(town._plan_beds(plan_path(t, w)).size(), beds())


# The children of a couple (t.people with couple cid).
func children_of(t: Dictionary, cid: String) -> Array:
	return (t.get("people", {}) as Dictionary).values().filter(func(p): return str(p.get("couple", "")) == cid)


# Every game day since the last (at most catch_days), in order: births due, conception rolls, child food.
func day_step(t: Dictionary, today: int) -> void:
	homes_fill(t)
	var last: int = int(t.get("family_day", today - 1))
	var from: int = maxi(last + 1, today - int(cfg.get("catch_days", 30)) + 1)

	for d in range(from, today + 1):
		_births(t, d)
		_conceive(t, d)
		_child_food(t)

	t["family_day"] = today
	child_beds_step(t, today)
	_prune_gifts(t, today)


func _mother_father(t: Dictionary, c: Dictionary) -> Array:
	var a: Dictionary = resident(t, str(c["ids"][0]))
	var b: Dictionary = resident(t, str(c["ids"][1]))

	if a.is_empty() or b.is_empty() or town._sex(a) == town._sex(b):
		return []   # same-sex couples do not conceive (orphans go to them first, F7)

	return [a, b] if town._sex(a) == "f" else [b, a]


# The month chance by the mother's age: month_top to top_to, a straight line down to month_low at low_at, then month_low to fertile_to.
func month_chance(mother_age: int, fertile_to: int, father_age: int) -> float:
	var top: float = float(cfg.get("month_top", 0.06))
	var low: float = float(cfg.get("month_low", 0.01))
	var top_to: int = int(cfg.get("top_to", 35))
	var low_at: int = int(cfg.get("low_at", 45))
	var m: float = 0.0

	if mother_age < 18 or mother_age >= fertile_to:
		m = 0.0
	elif mother_age <= top_to:
		m = top
	elif mother_age < low_at:
		m = lerpf(top, low, float(mother_age - top_to) / float(low_at - top_to))
	else:
		m = low

	return m * (0.5 if father_age > int(cfg.get("father_half_from", 60)) else 1.0)


# Why couple cid cannot conceive today ("" = it can). Gates: plan F2 rule 12.
func conceive_block(t: Dictionary, cid: String, d: int) -> String:
	var c: Dictionary = t.get("couples", {}).get(cid, {})
	var mf: Array = _mother_father(t, c)

	if mf.is_empty():
		return "same sex or gone"

	var mother: Dictionary = mf[0]
	fill(t, mother)
	var w: String = house_of(t, str(mother["id"]))
	var kids: int = children_of(t, cid).size()
	var due: int = int(mother.get("due_day", 0))

	if w == "" or str(t.get(w, {}).get("state", "")) != "built" or house_of(t, str(mf[1]["id"])) != w:
		return "no built house"

	if (t["homes"][w]["ids"] as Array).size() >= house_beds(t, w):
		return "no free child bed"

	if due > 0:
		return "pregnant"

	if kids >= int(c.get("wants", 0)):
		return "enough children"

	if age(mother) < 18 or age(mother) >= int(mother.get("fertile_to", 50)):
		return "mother's age"

	if mother.has("last_birth_day") and d - int(mother["last_birth_day"]) < YEAR_DAYS:
		return "a birth within a year"

	if relief(t, w) or surplus(t, w) < int(cfg.get("child_food_copper", 4)) * (kids + 1):
		return "short of money"

	return ""


# The household's daily surplus before child food: each adult's last wage less meals and the mortgage while owed.
func surplus(t: Dictionary, w: String) -> int:
	var hh: Dictionary = t.get("homes", {}).get(w, {})
	var day: Dictionary = town.cfg.get("day", {})
	var sum: int = 0

	for id in hh.get("ids", []):
		if town.staff.has(str(id)):
			sum += int(town.staff[str(id)].get("last_wage", 0)) - int(day.get("meals_copper", 16)) - (int(town.cfg.get("houses", {}).get("day_copper", 3)) if int(hh.get("owed", 0)) > 0 else 0)

	return sum


# Relief: the household's purses sum below relief_days days of its costs, in debt. Its mortgage pauses (ServerTown._pay_inn) and births stop.
func relief(t: Dictionary, w: String) -> bool:
	var hh: Dictionary = t.get("homes", {}).get(w, {})
	var purses: int = 0
	var cost: int = 0
	var day: Dictionary = town.cfg.get("day", {})

	for id in hh.get("ids", []):
		if town.staff.has(str(id)):
			purses += int(town.staff[str(id)].get("purse", 0))
			cost += int(day.get("meals_copper", 16)) + int(town.cfg.get("houses", {}).get("day_copper", 3))
		else:
			cost += int(cfg.get("child_food_copper", 4))

	return purses < -int(cfg.get("relief_days", 7)) * cost


func _conceive(t: Dictionary, d: int) -> void:
	for cid in _sorted(t.get("couples", {})):
		if conceive_block(t, str(cid), d) != "":
			continue

		var mf: Array = _mother_father(t, t["couples"][cid])
		var month: float = month_chance(age(mf[0]), int(mf[0].get("fertile_to", 50)), age(mf[1]))
		var day_chance: float = 1.0 - pow(1.0 - month, 1.0 / 30.0)

		if _rng(t, str(mf[0]["id"]), "conceive_%d" % d).randf() < day_chance:   # luck-exempt: an NPC's family, no player roll
			mf[0]["due_day"] = d + int(cfg.get("carry_days", 274))
			town._dirty = true


# True while a mother is off shift: the last leave_before game days before the birth and leave_after days after it.
func on_leave(rec: Dictionary) -> bool:
	var today: int = town._day(town._now())
	var due: int = int(rec.get("due_day", 0))

	if due > 0 and today >= due - int(cfg.get("leave_before", 30)):
		return true

	return rec.has("last_birth_day") and today < int(rec["last_birth_day"]) + int(cfg.get("leave_after", 30))


func _births(t: Dictionary, d: int) -> void:
	for cid in _sorted(t.get("couples", {})):
		var mf: Array = _mother_father(t, t["couples"][cid])

		if mf.is_empty() or int(mf[0].get("due_day", 0)) <= 0 or d < int(mf[0]["due_day"]):
			continue

		birth(t, str(cid), d)


# A child is born to couple cid on day d: a t.people record in the parents' house, its name, traits and news.
func birth(t: Dictionary, cid: String, d: int) -> Dictionary:
	var c: Dictionary = t["couples"][cid]
	var mf: Array = _mother_father(t, c)
	var mother: Dictionary = mf[0]
	var father: Dictionary = mf[1]
	var n: int = int(t.get("next_person", 1))
	var pid: String = "%s_p%d" % [str(t.get("id", "")), n]
	var rng: RandomNumberGenerator = _rng(t, pid, "birth")
	var sex: String = "f" if rng.randf() < 0.5 else "m"   # luck-exempt: an NPC's birth, no player roll
	var names: Array = (cfg.get("child_names_girls" if sex == "f" else "child_names_boys", ["Tam"]) as Array).duplicate()
	var taken: Array = children_of(t, cid).map(func(p): return str(p.get("name", "")))
	var free: Array = names.filter(func(x): return not taken.has(str(x)))
	var name: String = str((free if not free.is_empty() else names)[rng.randi() % (free if not free.is_empty() else names).size()])   # luck-exempt: as above
	var traits: Dictionary = {}

	for k in _sorted(mother.get("traits", {})):
		var mid: float = (float(mother["traits"].get(k, 50)) + float(father.get("traits", {}).get(k, 50))) * 0.5
		traits[k] = clampi(int(round(mid + rng.randf_range(-15.0, 15.0))), 0, 100)   # luck-exempt: as above

	var kid: Dictionary = {"id": pid, "town": str(t.get("id", "")), "name": name, "family_name": str(father.get("family_name", mother.get("family_name", ""))),
		"sex": sex, "born_day": d, "age_said": 0, "traits": traits, "parents": [str(mother["id"]), str(father["id"])], "couple": cid, "purse": 0}

	if not t.has("people"):
		t["people"] = {}

	t["people"][pid] = kid
	t["next_person"] = n + 1
	mother["due_day"] = 0
	mother["last_birth_day"] = d
	var w: String = house_of(t, str(mother["id"]))

	if w != "":
		(t["homes"][w]["ids"] as Array).append(pid)
		town._home_maps.erase(str(t.get("id", "")))

	var line: String = "%s and %s %s have a %s, %s" % [str(father.get("name", "")), str(mother.get("name", "")), kid["family_name"], "daughter" if sex == "f" else "son", name]
	town._log(t, line)
	add_news(t, line + ".")
	town._dirty = true
	return kid


# Each child eats once a day: a town yard food item, else child_food_copper from the parent with the larger purse into the town kitchen
# (the funds, as the larder meals). A household in relief eats at the town kitchen at no charge while the funds stand above the buy reserve
# (no copper made or lost); below it, nothing is charged and the log says so once until the household is fed again.
func _child_food(t: Dictionary) -> void:
	var copper: int = int(cfg.get("child_food_copper", 4))

	for pid in t.get("people", {}):
		var kid: Dictionary = t["people"][pid]
		var w: String = house_of(t, str(pid))

		if preload("res://src/stream/town_home_food.gd").eat_child(town, t, str(pid)) or (t.has("yard") and _eat_yard(t)):   # food plan F5a: the home pantry first
			continue

		if w != "" and relief(t, w):
			var hh: Dictionary = t["homes"][w]

			if int(t.get("funds_copper", 0)) - copper >= town._buy_reserve(t):
				hh.erase("short")   # the town kitchen feeds the child: no charge, no copper moves
			elif not hh.has("short"):
				hh["short"] = true
				town._log(t, "the %s household is short of food" % str(kid.get("family_name", "")))
			continue

		var payers: Array = (kid.get("parents", []) as Array).map(func(id): return resident(t, str(id))).filter(func(r): return not r.is_empty())

		if payers.is_empty():
			continue

		payers.sort_custom(func(a, b): return int(a.get("purse", 0)) > int(b.get("purse", 0)))
		payers[0]["purse"] = int(payers[0].get("purse", 0)) - copper
		t["funds_copper"] = int(t.get("funds_copper", 0)) + copper   # the town kitchen


static func _sorted(d: Dictionary) -> Array:   # a fixed order after a save reload (gate review F2)
	var keys: Array = d.keys()
	keys.sort()
	return keys


func _eat_yard(t: Dictionary) -> bool:
	for item in town._larder_foods():
		if town._yard_count(t, str(item)) > 0 and town._yard_take(t, str(item), 1) > 0:
			return true

	return false


# The admin town report's line: households, couples, children, pregnancies.
func homes_said(t: Dictionary) -> String:
	var homes: Dictionary = t.get("homes", {})

	if homes.is_empty():
		return ""

	var couples: int = (t.get("couples", {}) as Dictionary).size()
	var kids: int = (t.get("people", {}) as Dictionary).size()
	var due: int = 0

	for id in t.get("staff", []):
		if int(resident(t, str(id)).get("due_day", 0)) > 0:
			due += 1

	return "\nHouseholds: %d houses, %d couples, %d children, %d expecting." % [homes.size(), couples, kids, due] + household_lines(t)


# --- Slice F2c: child beds for a house laid before F2 (plan F2 rule 3). ---

# The pieces the family plan adds to the old plan (the child beds), in the house's frame.
func extra_pieces() -> Array:
	var hc: Dictionary = town.cfg.get("houses", {})
	var old: Array = town._plan_pieces(str(hc.get("plan_old", "")))
	var fam: Array = town._plan_pieces(str(hc.get("works", {}).get("plan", "")))
	return fam.slice(old.size()) if not old.is_empty() and fam.size() > old.size() else []


# True while child beds order `key` still has a bed left out for want of goods (t[key].left_out) or an order for its works not done (the
# rest order that builds it). The house becomes a family house only when its beds stand.
func _beds_owed(t: Dictionary, key: String) -> bool:
	if not ((t.get(key, {}) as Dictionary).get("left_out", []) as Array).is_empty():
		return true   # a bed left out for want of goods: the order stays until _reopen_left_out builds it (#3030 review: only beds that stand count)

	for job in t.get("jobs", []):
		if str(job.get("works", "")) == key and str(job.get("state", "")) != "done":
			return true

	return false


# One child beds order at a time: an old built house whose couple lives there and wants more children than it has gets the family plan's
# extra beds, laid by Pax and built by the workers from the yard (ServerTown.lay_extra). When the order stands the house is a family house.
func child_beds_step(t: Dictionary, today: int) -> void:
	for w in _sorted(t.get("homes", {})):
		var hh: Dictionary = t["homes"][w]
		var key: String = str(hh.get("beds_order", ""))

		if key == "":
			continue

		var state: String = str(t.get(key, {}).get("state", ""))

		if state == "built" and _beds_owed(t, key):
			return   # the rest order of a bed left out still builds: the key stays until it is done (review of the F2 refresh)

		if state == "built":   # shortcut: a bed piece refused at laying still counts as built (one child then sleeps on the floor spot); re-order later if seen
			hh["plan"] = "family"
			hh.erase("beds_order")
			(t.get("works", []) as Array).erase(key)   # an order, not a building of the town (the growth gate counts works)
			t.erase(key)
			add_news(t, "The %s house has child beds now." % _house_family_name(t, hh))
			town._dirty = true
		elif state in ["", "site"]:
			hh.erase("beds_order")   # refused or gone: try again later
			hh["beds_retry"] = today + int(cfg.get("beds_retry_days", 7))
			(t.get("works", []) as Array).erase(key)
			t.erase(key)
			town._dirty = true

		return   # one order at a time

	if not town.has_method("lay_extra") or extra_pieces().is_empty():
		return

	for cid in _sorted(t.get("couples", {})):
		var c: Dictionary = t["couples"][cid]
		var w: String = house_of(t, str(c["ids"][0]))

		if w == "" or house_of(t, str(c["ids"][1])) != w or _mother_father(t, c).is_empty():
			continue

		var hh: Dictionary = t["homes"][w]

		if str(hh.get("plan", "")) != "old" or str(t.get(w, {}).get("state", "")) != "built" or not t.get(w, {}).has("anchor"):
			continue

		if children_of(t, str(cid)).size() >= int(c.get("wants", 0)) or today < int(hh.get("beds_retry", 0)):
			continue

		var key: String = "beds_" + w

		if town.lay_extra(t, key, w, extra_pieces(), "child beds for %s" % w):
			hh["beds_order"] = key
		else:
			hh["beds_retry"] = today + int(cfg.get("beds_retry_days", 7))   # gate review F2c: a refused house waits; the next one gets its turn

		town._dirty = true
		return


func _house_family_name(t: Dictionary, hh: Dictionary) -> String:
	var ids: Array = hh.get("ids", [])
	return str(resident(t, str(ids[0])).get("family_name", "")) if not ids.is_empty() else ""


# --- Slice F3: family talk, gifts, household lines (plan F3_FAMILY_TALK_GIFTS_PLAN.md). ---

const InnFeast := preload("res://src/stream/inn_feast.gd")


# The dialogue effect {"family": what} (server_dialogue.gd): what the NPC says.
func effect(peer: int, npc_id: String, what: String) -> String:
	var rec: Dictionary = town.staff.get(npc_id, {})
	var t: Dictionary = town.town_of(str(rec.get("town", ""))) if not rec.is_empty() else {}

	if t.is_empty() or rec.has("vendor"):
		return str(_lines().get("none", "No family of my own yet."))

	return gift(t, rec, peer) if what == "gift" else family_line(t, rec)


func _lines() -> Dictionary:
	return cfg.get("lines", {})


# "I am Sela Miller, 26. My husband Bryn works the roads. Our son Tam is 1." Each part only when true.
func family_line(t: Dictionary, rec: Dictionary) -> String:
	fill(t, rec)
	var parts: Array = []
	var years: int = age(rec)
	parts.append("I am %s%s." % [full_name(rec), ", %d" % years if years >= 0 else ""])
	var mate_id: String = spouse_of(t, str(rec["id"]))
	var mate: Dictionary = resident(t, mate_id) if mate_id != "" else {}

	if not mate.is_empty():
		var words: String = str(cfg.get("role_words", {}).get(str(mate.get("role", "")), cfg.get("role_words", {}).get("", "works for the town")))
		parts.append("My %s %s %s." % ["wife" if town._sex(mate) == "f" else "husband", str(mate.get("name", "")), words])

	var kids: Array = (t.get("people", {}) as Dictionary).values().filter(func(p): return (p.get("parents", []) as Array).has(str(rec["id"])))
	kids.sort_custom(func(a, b): return int(a.get("born_day", 0)) < int(b.get("born_day", 0)))

	if kids.size() == 1:
		var k: Dictionary = kids[0]
		parts.append("Our %s %s is %d." % ["daughter" if str(k.get("sex", "")) == "f" else "son", str(k.get("name", "")), maxi(age(k), 0)] if age(k) >= 1
			else "We have a baby %s, %s." % ["daughter" if str(k.get("sex", "")) == "f" else "son", str(k.get("name", ""))])
	elif kids.size() > 1:
		var names: Array = kids.map(func(k): return "%s, %d" % [str(k.get("name", "")), maxi(age(k), 0)])
		parts.append("Our children are %s and %s." % [", ".join(names.slice(0, names.size() - 1)), names.back()])

	var mother: Dictionary = rec if town._sex(rec) == "f" else mate

	if int(mother.get("due_day", 0)) > 0:
		parts.append(str(_lines().get("expecting", "We are expecting a child.")))

	if mate.is_empty() and kids.is_empty():
		parts.append(str(_lines().get("none", "No family of my own yet.")))

	return " ".join(parts)


# The NPC's newest event within gift_days: {key, child} ({} when none). A wedding: key "wed_<cid>"; a birth: "birth_<pid>".
func gift_event(t: Dictionary, rec: Dictionary) -> Dictionary:
	var today: int = town._day(town._now())
	var days: int = int(cfg.get("gift_days", 72))
	var best: Dictionary = {}
	var best_day: int = -1
	var id: String = str(rec.get("id", ""))

	for cid in _sorted(t.get("couples", {})):
		var c: Dictionary = t["couples"][cid]

		if (c.get("ids", []) as Array).has(id) and today - int(c.get("wed_day", -9999)) < days and int(c.get("wed_day", -1)) > best_day:
			best_day = int(c["wed_day"])
			best = {"key": "wed_%s" % cid, "child": ""}

	for pid in _sorted(t.get("people", {})):
		var p: Dictionary = t["people"][pid]

		if (p.get("parents", []) as Array).has(id) and today - int(p.get("born_day", -9999)) < days and int(p.get("born_day", -1)) >= best_day:
			best_day = int(p["born_day"])
			best = {"key": "birth_%s" % pid, "child": str(p.get("name", ""))}

	return best


# "Give a gift": the first food in the pack (the feast rule). gift_min copper of value or more, first gift of this character for this
# event: rep_a_gift with the NPC (ServerItems.add_rep: the level weight and the town's share). The food goes to the town larder.
func gift(t: Dictionary, rec: Dictionary, peer: int) -> String:
	var lines: Dictionary = _lines()
	var ev: Dictionary = gift_event(t, rec)
	var items = town.items

	if ev.is_empty():
		return str(lines.get("no_event", "Thank you, but there is nothing to mark now."))

	if items == null:
		return str(lines.get("no_food", "You have no food to give."))

	if not t.has("yard"):
		return str(lines.get("no_yard", "Thank you, but we have nowhere to keep it yet."))   # gate review F3: never a gift lost

	var inv = items.inventory_of(peer)
	var slot: int = InnFeast.new().food_slot(items, inv)

	if slot < 0:
		return str(lines.get("no_food", "You have no food to give."))

	var before: Array = items._snapshot(inv)
	var took: Dictionary = inv.take_from_slot(slot, 1)
	items._send_changes(peer, inv, before)
	var number: int = int(took.get("number", 0))

	if int(took.get("count", 0)) < 1 or number == 0:
		return str(lines.get("no_food", "You have no food to give."))

	town._yard_goods(t, str(number), 1)   # shortcut: it goes onto the yard piles at once, with nobody carrying it (as a job board hand-in, town_board.gd); town stock

	if "_dirty" in items:
		items._dirty = true   # the pack changed: saved with the next save

	var key: String = str(items.key_of(peer))
	var gifts: Dictionary = t.get("gifts", {})
	var givers: Array = gifts.get(str(ev["key"]), [])
	var worth: float = float(town.board.unit_value(items.table.id_of(number))) if town.board != null else 0.0
	town._dirty = true

	if worth < float(cfg.get("gift_min", 5)) or givers.has(key):
		return str(lines.get("small", "Thank you, that is kind."))

	givers.append(key)
	gifts[str(ev["key"])] = givers
	t["gifts"] = gifts
	items.add_rep(peer, str(rec["id"]), int(cfg.get("rep_a_gift", 1)))
	var who: String = str(items._shown_name(peer))

	if str(ev["child"]) != "":
		return str(lines.get("thanks_child", "For %s? Thank you, %s. We will not forget it.")) % [str(ev["child"]), who]

	return str(lines.get("thanks_wed", "For our wedding? Thank you, %s. We will not forget it.")) % who


# The households for the admin report: "Miller: Bryn 27, Sela 26, Tam 1 (house_3, owed 412)", at most report_households.
func household_lines(t: Dictionary) -> String:
	var out: Array = []

	var order: Array = (t.get("homes", {}) as Dictionary).keys()
	order.sort_custom(func(a, b): return str(a).naturalnocasecmp_to(str(b)) < 0)   # house_2 before house_10

	var left: int = order.filter(func(h): return not (t["homes"][h].get("ids", []) as Array).is_empty()).size()   # households, not empty houses

	for w in order:
		if out.size() >= int(cfg.get("report_households", 12)):
			out.append("and %d more" % (left - out.size()))
			break

		var hh: Dictionary = t["homes"][w]
		var who: Array = []
		var fam_name: String = ""

		for id in hh.get("ids", []):
			var r: Dictionary = resident(t, str(id))

			if r.is_empty():
				continue

			fill(t, r)
			fam_name = fam_name if fam_name != "" else str(r.get("family_name", ""))
			who.append("%s %d" % [str(r.get("name", "")), maxi(age(r), 0)] if age(r) >= 0 else str(r.get("name", "")))

		if not who.is_empty():
			out.append("%s: %s (%s, owed %d)" % [fam_name, ", ".join(who), w, int(hh.get("owed", 0))])

	return "" if out.is_empty() else "\n" + "\n".join(out)


# Gift lists of events older than gift_days go (gate review F3: t.gifts only grew).
func _prune_gifts(t: Dictionary, today: int) -> void:
	var gifts: Dictionary = t.get("gifts", {})

	for k in gifts.keys():
		var day: int = -999999

		if str(k).begins_with("wed_"):
			day = int(t.get("couples", {}).get(str(k).trim_prefix("wed_"), {}).get("wed_day", -999999))
		elif str(k).begins_with("birth_"):
			day = int(t.get("people", {}).get(str(k).trim_prefix("birth_"), {}).get("born_day", -999999))

		if today - day >= int(cfg.get("gift_days", 72)):
			gifts.erase(k)
