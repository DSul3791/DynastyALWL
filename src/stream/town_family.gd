extends RefCounted
# NPC families (plan /mnt/project-files/design/NPC_FAMILIES_PLAN.md v5). Slice H1 (Dave 20 Dec 2026: "workers save their pocket money.
# With enough savings a worker can buy a house"; a birth trait, Enterprising, sets how likely):
# - Each staff record gets `enterprising` (0..100) and `family_name` on first use, each from its own seed (hash of id, founding time and
#   key), so an old save gets the same values on every load and ServerTown._hire keeps its roll order.
# - pay_day(t), once a pay day after the wage loop and before the tool and shop step: a house still owed whose owner (ids[0]) holds the
#   owed sum in the purse is paid off on a roll of enterprising / 100. The town funds take the copper; the log and t.news say so.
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

		if w != "" and (t["homes"][w]["ids"] as Array).size() < beds():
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
	var n: int = town._plan_beds(str(town.cfg.get("houses", {}).get("works", {}).get("plan", ""))).size()
	return n if n > 0 else 2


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
