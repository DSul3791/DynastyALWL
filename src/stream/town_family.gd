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

	if not rec.has("family_name"):
		var names: Array = cfg.get("family_names", ["Smith"])
		rec["family_name"] = str(names[_rng(t, id, "family_name").randi() % names.size()])   # luck-exempt: an NPC's name, no player roll


func full_name(rec: Dictionary) -> String:
	var fam: String = str(rec.get("family_name", ""))
	return str(rec.get("name", "")) if fam == "" else "%s %s" % [str(rec.get("name", "")), fam]


# Once a pay day (ServerTown's pay loop, after the wages, before the tool and shop step): old news goes, then each house still owed whose
# owner can pay it all may be paid off.
func pay_day(t: Dictionary) -> void:
	var today: int = town._day(town._now())
	_trim_news(t, today)
	var homes: Dictionary = t.get("homes", {})

	for w in homes:
		var hh: Dictionary = homes[w]
		var ids: Array = hh.get("ids", [])

		if int(hh.get("owed", 0)) <= 0 or ids.is_empty() or str(t.get(w, {}).get("state", "")) != "built":
			continue

		var rec: Dictionary = town.staff.get(str(ids[0]), {})

		if rec.is_empty():
			continue

		fill(t, rec)
		var owed: int = int(hh["owed"])

		if int(rec.get("purse", 0)) < owed:
			continue

		if _rng(t, str(rec["id"]), "payoff_%d" % today).randf() * 100.0 >= float(rec["enterprising"]):   # luck-exempt: an NPC's choice, no player roll
			continue

		rec["purse"] = int(rec["purse"]) - owed
		t["funds_copper"] = int(t.get("funds_copper", 0)) + owed
		hh["owed"] = 0
		var line: String = "%s paid off %s house" % [full_name(rec), "her" if town._sex(rec) == "f" else "his"]
		town._log(t, "%s (%d copper)" % [line, owed])
		add_news(t, line + ".")
		town._dirty = true


# True when this worker keeps his copper today instead of the shop walk: he is enterprising, his house is still owed, and he has every
# main tool his work needs (a missing tool is always bought).
func saving(t: Dictionary, rec: Dictionary) -> bool:
	fill(t, rec)

	if int(rec["enterprising"]) < int(cfg.get("save_from", 70)):
		return false

	var owes: bool = false

	for w in t.get("homes", {}):
		var hh: Dictionary = t["homes"][w]

		if int(hh.get("owed", 0)) > 0 and not (hh.get("ids", []) as Array).is_empty() and str(hh["ids"][0]) == str(rec.get("id", "")):   # the owner only: pay_day takes the owner's purse (H1; couples pool in H2)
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
	var ids: Array = hh.get("ids", [])
	var rec: Dictionary = town.staff.get(str(ids[0]), {}) if not ids.is_empty() else {}

	if not rec.is_empty():
		fill(t, rec)
		add_news(t, "%s paid off %s house." % [full_name(rec), "her" if town._sex(rec) == "f" else "his"])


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
