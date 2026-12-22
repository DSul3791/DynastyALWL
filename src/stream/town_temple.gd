extends RefCounted
# The town temple (TODO G6; DESIGN_IDEAS.md 8.11: non-denominational, "be safe, be kind, be generous"; it helps and demands nothing;
# donations improve the donor's reputation; the clergy talk like counsellors). Game rules now (Tom's and Pax's decisions, an AI later):
# - Pax lays the temple's plan (cfg works.temple, data/npcs/plans/temple.json) once the town reaches works.temple.min_stage (1 = hamlet,
#   town_growth.gd), after the pavilion. Prio 495 (TOWN_WORK_SYSTEM.md "Build order": it unlocks nothing).
# - Tom hires the temple keeper (staff role temple_keeper) once it stands and the funds hold a day of wages. On shift she stands behind
#   the altar (works.temple.work_at), facing the door.
# - Her talk (town_talk.json temple_keeper, dialogue effect {"temple": what}): "meal" gives meal_item once a game day per character;
#   "give" takes give_copper into the town funds and adds rep_a_gift with her (ServerItems.add_rep).
# The meal days and the gifts live in t.temple_book (t.temple is the works' build state, replaced as it is built).
# Read by src/stream/server_town.gd. Numbers are the thread's picks, open to Dave.

var _host: WeakRef   # ServerTown holds this helper: a weak link back, so the two never keep each other alive
var town:   # ServerTown
	get:
		return _host.get_ref()


func _init(host) -> void:
	_host = weakref(host)


func _wc() -> Dictionary:
	return town.cfg.get("works", {}).get("temple", {})


# Pax may lay the temple: the town has reached the stage for it.
func due(t: Dictionary) -> bool:
	return not _wc().is_empty() and int(t.get("stage", 0)) >= int(_wc().get("min_stage", 1))


# Once a day (the wage pay): a temple site not laid yet forgets the spots Pax checked (they are kept while a lot is levelled, and a
# site with no spot left starts again from the first), so he checks them again: lots and roads change as the town grows.
func day(t: Dictionary) -> void:
	var b: Dictionary = t.get("temple", {})

	if str(b.get("state", "")) != "site" or t.get("jobs", []).any(func(j): return str(j.get("id", "")).begins_with("%s_temple_lot" % t["id"])):
		return   # laid, or its lot is being levelled

	for key in town._spots.keys():
		if str(key).begins_with("%s_temple_" % t["id"]):
			town._spots.erase(key)

	b["try"] = 0


# Tom hires the keeper once the temple stands (one row; the funds hold a day of wages).
func hire(t: Dictionary) -> void:
	if str(t.get("temple", {}).get("state", "")) != "built" or town._has_role(t, "temple_keeper") or int(t.get("funds_copper", 0)) < town._wages_a_day(t):
		return

	var rec: Dictionary = town._hire_role(t, "temple_keeper")

	if rec.is_empty():
		return

	town._log(t, "Tom hired %s to keep the temple" % str(rec.get("name", "")))

	if town.roster_changed.is_valid():
		town.roster_changed.call()


# Where the keeper stands on shift: behind the altar, on the floor. INF before the temple stands.
func keeper_spot(t: Dictionary) -> Vector3:
	var b: Dictionary = t.get("temple", {})

	if str(b.get("state", "")) != "built" or not b.has("at") or not b.has("anchor"):
		return Vector3.INF

	return Vector3(float(b["at"][0]), float(b["anchor"][1]) + float(_wc().get("floor_dy", 0.3)), float(b["at"][1]))


# Her talk effects: what = "meal" or "give". What she says back.
func talk(peer: int, npc_id: String, what: String) -> String:
	var rec: Dictionary = town.staff.get(npc_id, {})
	var t: Dictionary = town.town_of(str(rec.get("town", "")))
	var items = town.items

	if t.is_empty() or items == null:
		return "Be safe, be kind, be generous."

	var who: String = str(items.key_of(peer))
	var book: Dictionary = t.get("temple_book", {})
	var row: Dictionary = book.get(who, {})
	t["temple_book"] = book

	if what == "meal":
		var today: int = town._day(town._now())

		if int(row.get("meal_day", -1)) == today:
			return "You ate here today, friend. Come back tomorrow. Nobody goes hungry here."

		items.give_to(peer, str(_wc().get("meal_item", "trail_bread")), 1)
		row["meal_day"] = today
		book[who] = row
		town._dirty = true
		return "Here, take this bread. It costs nothing. Eat, and rest a while."

	if what == "give":
		var copper: int = int(_wc().get("give_copper", 5))

		if not items.take_coins(peer, copper):
			return "Keep your coins, friend. A kind word is a gift too."

		t["funds_copper"] = int(t.get("funds_copper", 0)) + copper
		items.add_rep(peer, npc_id, int(_wc().get("rep_a_gift", 1)))
		var before: int = int(row.get("given", 0))
		row["given"] = before + copper
		book[who] = row
		town._log(t, "a visitor gave %d copper at the temple" % copper)
		town._dirty = true

		if before < int(_wc().get("friend_copper", 50)) and int(row["given"]) >= int(_wc().get("friend_copper", 50)):
			return "Thank you. You have given %d copper. The town will remember you as its friend." % int(row["given"])

		return "Thank you. It feeds the hungry and keeps the roof dry."

	return "Be safe, be kind, be generous."
