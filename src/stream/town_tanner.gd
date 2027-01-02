extends RefCounted

const TownTrades := preload("res://src/stream/town_trades.gd")

# The tanner's instruction set (Dave 25 Dec 2026, R-NPC-JOB-SETS: one set a job title, never combined). Static functions; `town` is the
# ServerTown node. Moved out of server_town.gd as it was (no rule change).
# The town tanner (Town_Trades_Design.md 8 and T6; Dave 22 Dec 2026: "everything required to make the town run itself and grow and to build
# an economy must get built"). Once his shop stands he is hired (works.tanner_shop.staff, a new NPC) and Pax lays his stations beside it
# (tan_table, tan_rack, tan_dry). On shift, in person, in this order: at the warehouse desk (the yard's goods piles before it stands) he sells his leather and straps to the town and
# buys hides (scraped ones first) and tannin bark (TownTrades: his purse, the ledger); at the drying rack he takes off the hides that have
# dried (processed_hide) and puts his raw hides on it (server_items.crew_dry_put, with his Scraper as a player's put): the rack dries them
# in 24 game hours (drying.json hide; the spoil tick, rain and season as any rack; B3 review 1 Jan 2027: he scraped them at once); at the town well (centre.well) he draws a water for each hide he can tan; at the tanning rack a scraped hide, 2
# bark and a water become Leather; at the leatherworking table he cuts 1 leather a batch into 2 straps while the yard holds fewer than strap_keep.
# A station not built yet: he keeps the goods until it stands. Each step takes tanner.craft_s (the recipes') x count x time_x of game time. Thread
# picks, open to Dave: his own knife and hide scraper (no tool store draw yet); the nearest free lot in the trade quarter (the design's
# farthest-lot rule waits); heavy leather and leather goods later. A hired tanner brings one Scraper in his bag (start kit, once, like tools.start for the workers);
# without one he puts no hide on the rack (NPC same rules). ---
static func plan(town, t: Dictionary, rec: Dictionary, npc: Dictionary) -> Dictionary:
	var tc: Dictionary = town.cfg.get("tanner", {})

	if float(rec.get("busy_until", 0.0)) > town._now() and rec.has("busy_at"):
		return {"face": town._v3(Vector2(float(rec["busy_at"][0]), float(rec["busy_at"][1]))), "work": true}

	var bag: Dictionary = rec.get("bag", {})
	rec["bag"] = bag

	if not rec.has("kit"):
		rec["kit"] = true
		bag["hide_scraper"] = int(bag.get("hide_scraper", 0)) + 1

	var hides: int = int(bag.get("hide", 0))
	var scraped: int = int(bag.get("processed_hide", 0))
	var bark_a: int = int(tc.get("bark_a_leather", 2))
	var water_a: int = int(tc.get("water_a_leather", 1))
	var dry: Vector3 = town._station_at(t, "tan_dry")
	var rack: Vector3 = town._station_at(t, "tan_rack")
	var table: Vector3 = town._station_at(t, "tan_table")
	var fresh: Vector3 = town._v3(Vector2(float(t["centre"]["well"][0]), float(t["centre"]["well"][1]))) if t.get("centre", {}).has("well") else Vector3.INF   # the town well (design 8)
	var yard_at: Vector3 = town._desk_at(t) if t.has("warehouse") else Vector3.INF   # the warehouse is the counter (design 9): at the keeper's desk
	yard_at = town._goods_spot(t["yard"], 0) if yard_at == Vector3.INF and t.has("yard") else yard_at   # no warehouse yet: at the yard's goods piles
	var tan_n: int = mini(scraped, floori(float(bag.get("tannin_bark", 0)) / float(bark_a)))
	var on_rack: int = _on_rack(town, t, "hide")
	var dried: int = _on_rack(town, t, "processed_hide")

	if (dried > 0 or (hides > 0 and _has_scraper(rec))) and dry != Vector3.INF and int(rec.get("rack_hour", -1)) != floori(town._now() / 3600.0):
		return _tanner_at(town, t, rec, npc, dry, "rack", hides if _has_scraper(rec) else 0)

	if tan_n > 0 and rack != Vector3.INF and int(bag.get("water", 0)) < tan_n * water_a and fresh != Vector3.INF:
		return _tanner_at(town, t, rec, npc, fresh, "water", tan_n * water_a - int(bag.get("water", 0)))

	if tan_n > 0 and rack != Vector3.INF and int(bag.get("water", 0)) >= tan_n * water_a:
		return _tanner_at(town, t, rec, npc, rack, "leather", tan_n)

	if int(bag.get("leather", 0)) > 0 and table != Vector3.INF and not bool(rec.get("cut", false)) and town._yard_count(t, "leather_strap") + int(bag.get("leather_strap", 0)) < int(tc.get("strap_keep", 10)):
		return _tanner_at(town, t, rec, npc, table, "leather_strap", 1)

	var room: int = int(tc.get("batch", 4)) - hides - scraped - on_rack - dried
	var want: bool = int(bag.get("leather", 0)) + int(bag.get("leather_strap", 0)) > 0 \
		or (room > 0 and town._yard_count(t, "processed_hide") + town._yard_count(t, "hide") > 0) \
		or (scraped > tan_n and town._yard_count(t, "tannin_bark") > 0)

	var goods: bool = int(bag.get("leather", 0)) + int(bag.get("leather_strap", 0)) > 0

	if yard_at != Vector3.INF and want and (goods or int(rec.get("yard_hour", -1)) != floori(town._now() / 3600.0)):
		return _tanner_at(town, t, rec, npc, yard_at, "yard", 0)

	return {}


# He walks to `at`; there he does `what` for n (a recipe, the water or the yard) and stays there its time.
static func _tanner_at(town, t: Dictionary, rec: Dictionary, npc: Dictionary, at: Vector3, what: String, n: int) -> Dictionary:
	var tc: Dictionary = town.cfg.get("tanner", {})

	if Vector2(at.x - npc["pos"].x, at.z - npc["pos"].z).length() > float(tc.get("water_m" if what == "water" else "stand_m", 2.0)):
		return {"goal": town._via_road(rec, npc, at), "mps": 1.3}

	var bag: Dictionary = rec["bag"]
	var name: String = str(rec.get("name", ""))
	var secs: float = 0.0

	if what == "yard":
		rec["yard_hour"] = floori(town._now() / 3600.0)   # once a game hour, so an empty yard is not walked to again and again
		rec.erase("cut")
		var paid: int = 0

		for item in ["leather", "leather_strap"]:
			paid += TownTrades.town_sell(town, t, rec, item, int(bag.get(item, 0)))
			bag.erase(item)

		var drying: int = _on_rack(town, t, "hide") + _on_rack(town, t, "processed_hide")   # his hides on the rack, drying or dried
		var room: int = int(tc.get("batch", 4)) - int(bag.get("hide", 0)) - int(bag.get("processed_hide", 0)) - drying

		for item in ["processed_hide", "hide"]:   # the scraped ones first: they wait for bark
			var got: int = TownTrades.town_buy(town, t, rec, item, room)
			bag[item] = int(bag.get(item, 0)) + got
			room -= got

		var bark_want: int = (int(bag.get("hide", 0)) + int(bag.get("processed_hide", 0)) + drying) * int(tc.get("bark_a_leather", 2)) - int(bag.get("tannin_bark", 0))
		bag["tannin_bark"] = int(bag.get("tannin_bark", 0)) + (TownTrades.town_buy(town, t, rec, "tannin_bark", bark_want) if bark_want > 0 else 0)
		town._log(t, "%s at the warehouse yard: sold leather for %d copper; carries %d hides, %d scraped, %d bark" % [name, paid, int(bag.get("hide", 0)), int(bag.get("processed_hide", 0)), int(bag["tannin_bark"])])
	elif what == "water":
		bag["water"] = int(bag.get("water", 0)) + n
		secs = float(tc.get("water_s", 30.0))
	elif what == "rack":
		rec["rack_hour"] = floori(town._now() / 3600.0)   # once a game hour, so a full rack is not walked to again and again
		var id: int = int(t["tan_dry"].get("id", -1))
		var got: int = maxi(int(town.items.crew_store_take(id, "processed_hide", 1 << 20)), 0)
		var put: int = maxi(int(town.items.crew_dry_put(id, "hide", n, _has_scraper(rec))), 0) if n > 0 else 0
		bag["processed_hide"] = int(bag.get("processed_hide", 0)) + got
		bag["hide"] = int(bag.get("hide", 0)) - put
		secs = _tan_secs(town, "processed_hide", put)   # the scraping as each hide goes on the rack
		if got + put > 0:
			town._log(t, "%s took %d dried hides off the drying rack and put %d hides on it" % [name, got, put])
	elif what == "leather":
		bag["processed_hide"] = int(bag["processed_hide"]) - n
		bag["tannin_bark"] = int(bag["tannin_bark"]) - n * int(tc.get("bark_a_leather", 2))
		bag["water"] = int(bag["water"]) - n * int(tc.get("water_a_leather", 1))
		bag["leather"] = int(bag.get("leather", 0)) + n
		secs = _tan_secs(town, "leather", n)
		town._log(t, "%s tanned %d leather" % [name, n])
	elif what == "leather_strap":
		bag["leather"] = int(bag["leather"]) - 1
		rec["cut"] = true   # one leather a batch into straps; the rest is sold as leather
		bag["leather_strap"] = int(bag.get("leather_strap", 0)) + int((town.items.crew_recipe("leather_strap") if town.items != null else {}).get("gives", 2))
		secs = _tan_secs(town, "leather_strap", 1)
		town._log(t, "%s cut leather straps" % name)

	for item in bag.keys():
		if int(bag[item]) <= 0:
			bag.erase(item)

	rec["busy_until"] = town._now() + secs
	rec["busy_at"] = [at.x, at.z]
	town._dirty = true
	return {"face": at, "work": true}


# How many of `item` the tanner's drying rack holds (0 when it does not stand).
static func _on_rack(town, t: Dictionary, item: String) -> int:
	if str(t.get("tan_dry", {}).get("state", "")) != "built" or town.items == null:
		return 0

	return maxi(int(town.items.crew_store_count(int(t["tan_dry"].get("id", -1)), item)), 0)


static func _has_scraper(rec: Dictionary) -> bool:
	return int((rec.get("bag", {}) as Dictionary).get("hide_scraper", 0)) > 0


static func _tan_secs(town, item: String, n: int) -> float:
	var tc: Dictionary = town.cfg.get("tanner", {})
	return float(tc.get("craft_s", {}).get(item, 20.0)) * float(n) * float(tc.get("time_x", 24.0))   # craft_s: the recipes' own (recipes.json)
