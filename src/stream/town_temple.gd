extends RefCounted
# The town temple (TODO G6; DESIGN_IDEAS.md 8.11: non-denominational, "be safe, be kind, be generous"; it helps and demands nothing;
# donations improve the donor's reputation; the clergy talk like counsellors). Game rules now (Tom's and Pax's decisions, an AI later):
# - Pax lays the temple's plan (cfg works.temple, data/npcs/plans/temple.json) once the town reaches works.temple.min_stage (1 = hamlet,
#   town_growth.gd), after the pavilion. Prio 495 (TOWN_WORK_SYSTEM.md "Build order": it unlocks nothing).
# - Tom hires the temple keeper (staff role temple_keeper) once it stands and the funds hold a day of wages. On shift she stands behind
#   the altar (works.temple.work_at) on the floor, facing the door (works.temple.face_at).
# - Her talk (town_talk.json temple_keeper, dialogue effect {"temple": what}): "meal" serves a bowl (TownFood: food.bowl_kcal off the
#   town's larder, eaten on the spot, no item; only while the larder holds its green level) once a game day per character
#   (the temple pantry of goodwill gifts first, town_goodwill.gd);
#   "food" takes up to a ration of his fresh food into the temple pantry (food plan F6b, _food_gift);
#   "give" takes give_copper into the town funds and adds rep_a_gift with her (ServerItems.add_rep).
# - "sick" answers "Is anyone sick?" with the healer's rounds list (town_healer.gd list_text).
# The meal days and the gifts live in t.temple_book (t.temple is the works' build state, replaced as it is built).
# Read by src/stream/server_town.gd. Numbers are the thread's picks, open to Dave.

const TownFood := preload("res://src/stream/town_food.gd")   # the bowl off the larder (food plan F1)
const TownGoodwill := preload("res://src/stream/town_goodwill.gd")   # the bowl off the pantry first (food plan F6a)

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

	if str(b.get("state", "")) != "site" or t.get("jobs", []).any(func(j): return str(j.get("id", "")).begins_with("%s_temple_lot" % t["id"]) and str(j.get("state", "")) != "done"):
		return   # laid, or its lot is being levelled

	for key in town._spots.keys():
		if str(key).begins_with("%s_temple_" % t["id"]):
			town._spots.erase(key)

	b["try"] = 0


# Tom hires the keeper once the temple stands (one row; the funds hold a day of wages).
func hire(t: Dictionary) -> void:
	if str(t.get("temple", {}).get("state", "")) != "built" or town._has_role(t, "temple_keeper") or int(t.get("funds_copper", 0)) < town.growth.cash_a_day(t):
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


# Where she faces at the altar: the temple's door (works.temple.face_at in the plan's frame).
func keeper_face(t: Dictionary, spot: Vector3) -> Vector3:
	var b: Dictionary = t.get("temple", {})
	var at: Array = _wc().get("face_at", [4.0, 2.0])
	var base: Vector3 = Vector3(float(b["anchor"][0]), spot.y, float(b["anchor"][2]))
	return base + Vector3(float(at[0]), 0.0, float(at[1])).rotated(Vector3.UP, deg_to_rad(float(b.get("yaw", 0.0))))


# The keeper's floor height on the temple's foundations (inside the temple she walks on its floor, not the ground under it: server_npcs floor_y).
# NAN elsewhere, and for every other NPC.
func floor_y(t: Dictionary, rec: Dictionary, pos: Vector3) -> float:
	if str(rec.get("role", "")) != "temple_keeper":
		return NAN

	var spot: Vector3 = keeper_spot(t)

	if spot == Vector3.INF:
		return NAN

	var b: Dictionary = t["temple"]
	var local: Vector3 = (pos - Vector3(float(b["anchor"][0]), pos.y, float(b["anchor"][2]))).rotated(Vector3.UP, -deg_to_rad(float(b.get("yaw", 0.0))))
	var box: Array = _wc().get("floor_box", [-2.0, -10.0, 10.0, 2.0])   # the foundations in the plan's frame: [x0, z0, x1, z1], porch included

	if local.x < float(box[0]) or local.x > float(box[2]) or local.z < float(box[1]) or local.z > float(box[3]):
		return NAN

	return spot.y


# Her talk effects: what = "meal" or "give". What she says back.
func talk(peer: int, npc_id: String, what: String) -> String:
	var rec: Dictionary = town.staff.get(npc_id, {})
	var t: Dictionary = town.town_of(str(rec.get("town", "")))
	var items = town.items

	if t.is_empty() or items == null:
		return "Be safe, be kind, be generous."

	if what == "camp_bowl":   # NOT temple work: the camp cook's bowl for a player (food plan F7b) rides the dialogue's "temple" effect, so no dialogue file changes
		return preload("res://src/stream/town_camp_cook.gd").bowl(town, t, rec, peer)

	var who: String = str(items.key_of(peer))
	var book: Dictionary = t.get("temple_book", {})
	var row: Dictionary = book.get(who, {})
	t["temple_book"] = book

	if what == "sick":   # the healer's rounds (town_healer.gd): who is sick, where, and what they need
		return town.healer.list_text(t, peer) if town.get("healer") != null else "Nobody is sick today."

	if what == "meal":
		var today: int = town._day(town._now())

		if int(row.get("meal_day", -1)) == today:
			return "You ate here today, friend. Come back tomorrow. Nobody goes hungry here."

		if TownFood.full(items, peer):
			return "You are not hungry, friend. Keep the bowl for one who is."

		if not TownGoodwill.take_bowl(town, t) and not TownFood.take_bowl(town, t):   # the pantry (goodwill gifts, F6a), else the larder at green (F1)
			return "The pantry is bare today, friend. I am sorry. Come back tomorrow."

		TownFood.feed_peer(items, peer, TownFood.bowl_kcal(town))
		row["meal_day"] = today
		book[who] = row
		town._dirty = true
		return "Sit, and eat this bowl. It costs nothing. Rest a while."

	if what == "food":   # a player's food gift for the pantry (food plan F6b, 3.9)
		return _food_gift(peer, npc_id, t, row, book, who)

	if what == "give":
		var copper: int = int(_wc().get("give_copper", 5))

		if not items.take_coins(peer, copper):
			return "Keep your coins, friend. A kind word is a gift too."

		t["funds_copper"] = int(t.get("funds_copper", 0)) + copper
		items.add_rep(peer, npc_id, int(_wc().get("rep_a_gift", 1)))

		if int(row.get("temple_day", -1)) != town._day(town._now()):   # the temple's own standing (R-SOCIAL-REPUTATION): once a game day
			row["temple_day"] = town._day(town._now())
			items.add_group_rep(peer, "temple:" + str(t["id"]), int(_wc().get("rep_a_gift", 1)))

		var before: int = int(row.get("given", 0))
		row["given"] = before + copper
		book[who] = row
		town._log(t, "a visitor gave %d copper at the temple" % copper)
		town._dirty = true

		if before < int(_wc().get("friend_copper", 50)) and int(row["given"]) >= int(_wc().get("friend_copper", 50)):
			return "Thank you. You have given %d copper. The town will remember you as its friend." % int(row["given"])

		return "Thank you. It feeds the hungry and keeps the roof dry."

	return "Be safe, be kind, be generous."


# Up to one ration (TownFood.ration_kcal) of the fresh food in his pack, the most kcal an item first, into the temple pantry. Food under half
# fresh is refused (rotten food too), and so is an item of which any stack is stale or still maturing (take_from takes from any stack of the
# item number). A gift of a full ration raises his temple standing; one rise a game day for coin or food (row.temple_day, as the coin gift).
func _food_gift(peer: int, npc_id: String, t: Dictionary, row: Dictionary, book: Dictionary, who: String) -> String:
	var items = town.items
	var inv = items.inventory_of(peer)

	if inv == null:
		return "Keep it, friend. A kind word is a gift too."

	var ration: int = TownFood.ration_kcal(town)
	var per: Dictionary = {}   # item id -> [count, kcal each]; an item with any stale or maturing stack is left out (take_from may take any stack)
	var stale: Dictionary = {}

	for i in inv.numbers.size():
		var num: int = int(inv.numbers[i])
		var id: String = str(items.table.id_of(num)) if num > 0 else ""
		var k: int = TownFood.kcal_of(town, id) if id != "" else 0

		if k <= 0 or int(inv.counts[i]) <= 0:
			continue

		if inv.maturing_at(i) or float(items.table.freshness(num, int(inv.wear[i]) if i < inv.wear.size() else 0)) < float(_wc().get("gift_fresh", 0.5)):
			stale[id] = true
		else:
			per[id] = [int(per.get(id, [0, k])[0]) + int(inv.counts[i]), k]

	var stacks: Array = []   # [item id, count, kcal each]

	for id in per:
		if not stale.has(id):
			stacks.append([id, int(per[id][0]), int(per[id][1])])

	if stacks.is_empty():
		return "Thank you, friend, but the pantry takes only fresh food. Bring what you can spare another day."

	stacks.sort_custom(func(a, b): return int(a[1]) * int(a[2]) > int(b[1]) * int(b[2]))
	var got: int = 0
	var said: Array = []

	for st in stacks:
		if got >= ration:
			break

		var n: int = mini(int(st[1]), ceili(float(ration - got) / float(st[2])))

		if n > 0 and items.take_from(peer, str(st[0]), n, true):   # ready only: no maturing batch
			TownGoodwill.pantry_add(town, t, str(st[0]), n)
			got += n * int(st[2])
			said.append("%d %s" % [n, str(items.table.name_of(items.table.number_of(str(st[0]))))])

	if got <= 0:
		return "Keep it, friend. A kind word is a gift too."

	town._log(t, "a visitor gave %s to the temple pantry" % ", ".join(said))
	town._dirty = true

	if got >= ration and int(row.get("temple_day", -1)) != town._day(town._now()):   # the temple's own standing: once a game day, for coin or food (plan 3.9)
		row["temple_day"] = town._day(town._now())
		items.add_rep(peer, npc_id, int(_wc().get("rep_a_gift", 1)))
		items.add_group_rep(peer, "temple:" + str(t["id"]), int(_wc().get("rep_a_gift", 1)))
		book[who] = row
		return "Thank you. %s will feed the hungry. The town will remember it." % ", ".join(said)

	return "Thank you. %s will feed the hungry." % ", ".join(said)
