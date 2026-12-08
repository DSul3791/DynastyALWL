extends SceneTree

# Clothing noise and stealth (Dave 5 Dec 2026, R-CLOTH-STEALTH-GEAR; docs/design/STEALTH_GEAR.md): the loudest worn piece is heard, the outer
# layer is seen, standing still clothes are silent, people read dark clothes by day and night, and the whole effect stays inside the cap.
#   godot --headless --path . --script res://src/worldgen/tools/test_stealth_gear.gd

const AnimalsScript := preload("res://src/stream/server_animals.gd")
const GearStealth := preload("res://src/shared/gear_stealth.gd")
const WornLook := preload("res://src/client/worn_look.gd")

var failures: int = 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func near(a: float, b: float) -> bool:
	return absf(a - b) < 0.001


func _init() -> void:
	var clothing: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/clothing.json"))
	var items: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/items.json"))["items"]
	var cfg: Dictionary = clothing["stealth"]
	var layers: Dictionary = clothing["layers"]
	var pieces: Callable = func(ids: Array) -> Array: return ids.map(func(item_id): return [item_id, items[item_id]])

	# Rows: by fabric, mail by fabric and layer, own item rows, none for a bag.
	check(near(float(GearStealth.row_of("mail_shirt", items["mail_shirt"], cfg)[0]), 1.4), "a mail shirt jingles (metal:mail)")
	check(GearStealth.row_of("leather_belt", items.get("leather_belt", {}), cfg).is_empty(), "a belt has no stealth row")
	check(GearStealth.of([], cfg, layers) == GearStealth.PLAIN, "nothing worn is plain clothes")

	# The loudest piece is heard; the cloak over the mail is what is seen.
	var mail_cloak: Array = GearStealth.of(pieces.call(["mail_shirt", "wool_cloak", "wool_trousers"]), cfg, layers)
	check(near(float(mail_cloak[0]), 1.4), "mail under a wool cloak still jingles: %s" % str(mail_cloak))
	var body: float = float(cfg["look_parts"]["body"])
	var legs: float = float(cfg["look_parts"]["legs"])
	var head: float = float(cfg["look_parts"]["head"])
	var want_day: float = (body * 1.0 + legs * 1.0 + head * 1.0) / (body + legs + head)   # wool cloak, wool trousers, bare head
	check(near(float(mail_cloak[GearStealth.LOOK_DAY]), want_day), "the cloak hides the mail's shine by day: %s" % str(mail_cloak))
	var mail_bare: Array = GearStealth.of(pieces.call(["mail_shirt", "wool_trousers"]), cfg, layers)
	check(float(mail_bare[GearStealth.LOOK_DAY]) > float(mail_cloak[GearStealth.LOOK_DAY]), "without the cloak the mail shines by day")

	# A dress covers the legs too (spans).
	var dress: Array = GearStealth.of(pieces.call(["linen_dress"]), cfg, layers)
	check(near(float(dress[GearStealth.LOOK_NIGHT]), (body * 1.3 + legs * 1.3 + head) / (body + legs + head)), "a linen dress shows on body and legs at night: %s" % str(dress))

	# The ghillie suit covers the legs too (stealth.covers): over wool trousers its look is the whole outfit's.
	var ghillie: Array = GearStealth.of(pieces.call(["ghillie_suit", "wool_trousers"]), cfg, layers)
	check(near(float(ghillie[GearStealth.LOOK_ANIMALS]), (body * 0.4 + legs * 0.4 + head) / (body + legs + head)), "a ghillie suit hides body and legs from animals: %s" % str(ghillie))
	check(near(float(GearStealth.of(pieces.call(["stealthy_leather_jerkin", "soft_boots"]), cfg, layers)[0]), 0.8), "stealthy leather with soft boots: the jerkin is the loudest at 0.8")

	# Noise by stance; still is silent but a quiet outfit stays quiet.
	var grass: Array = GearStealth.of(pieces.call(["grass_cloak"]), cfg, layers)
	check(near(GearStealth.noise(grass, 0, true), 1.3) and near(GearStealth.noise(grass, 3, true), 0.7), "a fiber cloak: loud walking, quiet crawling")
	check(near(GearStealth.noise(mail_bare, 0, false), 1.0), "standing still, mail makes no noise")
	check(near(GearStealth.noise(GearStealth.of(pieces.call(["wool_tunic"]), cfg, layers), 1, false), 0.9), "standing still, wool stays quiet")

	# Eyes or ears: hidden only the noise counts; seen, whichever reaches farther; capped.
	check(near(GearStealth.factor(grass, 3, true, false, "day", 0.0, cfg), 0.7), "crawling hidden in a fiber cloak: only its noise")
	check(near(GearStealth.factor(grass, 0, true, false, "day", 1.0, cfg), 1.3), "walking seen in a fiber cloak: the rustle carries farther than the look")
	check(near(GearStealth.factor(grass, 3, false, false, "day", 1.0, cfg), float(grass[GearStealth.LOOK_ANIMALS])), "lying still, seen in a fiber cloak: only its look counts")
	check(near(GearStealth.factor([2.0, 2.0, 2.0, 2.0, 2.0, 2.0], 0, true, false, "day", 1.0, cfg), float(cfg["cap"][1])), "capped above")
	check(near(GearStealth.factor([0.3, 0.3, 0.3, 0.3, 0.3, 0.3], 0, true, false, "day", 1.0, cfg), float(cfg["cap"][0])), "capped below")
	var dark: Array = [0.8, 0.8, 0.8, 0.9, 1.3, 0.6]
	check(GearStealth.factor(dark, 1, true, true, "night", 1.0, cfg) < GearStealth.factor(dark, 1, true, true, "day", 1.0, cfg), "dark gear is harder for people to see at night than by day")
	check(GearStealth.hint("grass_cloak", items["grass_cloak"], cfg).begins_with("Noisy when you walk"), "the tooltip names a fiber cloak's rustle")

	# The server: a rabbit senses a player in mail from farther and in a fibre cloak, crawling, from nearer; a bandit reads the hour.
	var a = AnimalsScript.new()
	a.ground_height = func(_x, _z): return 10.0
	a.blocked = func(_x, _z): return false
	a.player_positions = func(): return [Vector3(12.0, 10.0, 0.0)]
	a.player_stances = func(): return [1]
	a.player_gear = func(): return [mail_bare]
	a.wind = func(): return {"wind": 0.0, "wind_dir": 0.0}
	a.setup()
	a.traits = false
	a.rng.seed = 3

	for sp in a.cfg["species"]:
		a.cfg["species"][sp]["target_per_player"] = 0

	var id: int = a.spawn("rabbit", 0.0, 0.0)
	a.animals[id]["heading"] = 0.0
	a.tick(0.05)
	check(a._gear.size() == 1 and a._gear[0] == mail_bare, "the noise sample reads each player's gear")
	var r: Dictionary = a.animals[id]
	var def: Dictionary = a.species_def("rabbit")
	var p: Vector3 = Vector3(12.0, 10.0, 0.0)
	a._moving = [true]
	var in_mail: float = a._sense_factor(r, def, p, 12.0, 1, 1.0, 0.0, 0)
	a._gear = [GearStealth.PLAIN]
	var plain: float = a._sense_factor(r, def, p, 12.0, 1, 1.0, 0.0, 0)
	a._gear = [grass]
	var crawl_grass: float = a._sense_factor(r, def, p, 12.0, 3, 1.0, 0.0, 0)
	a._gear = [GearStealth.PLAIN]
	var crawl_bare: float = a._sense_factor(r, def, p, 12.0, 3, 1.0, 0.0, 0)
	check(in_mail > plain * 1.25, "crouching in mail toward a rabbit is sensed from farther (%.3f vs %.3f)" % [in_mail, plain])
	check(crawl_grass < crawl_bare * 0.8, "crawling in a fiber cloak is sensed from nearer (%.3f vs %.3f)" % [crawl_grass, crawl_bare])
	check(near(a._gear_factor(r, 1, 1.0, -1), 1.0), "a dog (no player) has no gear")
	a._gear = [dark]
	var hour: Array = [12.0]
	a.hour_now = func(): return hour[0]
	var bandit: Dictionary = {"sp": "bandit"}
	var by_day: float = a._gear_factor(bandit, 1, 1.0, 0)
	hour[0] = 1.0
	var by_night: float = a._gear_factor(bandit, 1, 1.0, 0)
	check(by_night < by_day, "a bandit sees dark gear less at night (%.3f) than at noon (%.3f)" % [by_night, by_day])
	check(near(a._gear_factor(r, 1, 0.0, 0), 0.8), "a hidden player in dark gear: only its noise for the rabbit")

	# Worn looks (Lane A worn pictures 6 Dec 2026): studded leather shows metal studs; the ghillie suit covers chest, back and shoulders with tufts.
	var worn: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items/worn.json"))["items"]
	var studs: Array = WornLook.studs_of(WornLook.parts_of("jerkin", 0.03))
	check(bool(worn["studded_leather_jerkin"].get("studs", false)) and not bool(worn["leather_jerkin"].get("studs", false)), "only studded leather has studs")
	check(studs.size() >= 8 and studs.all(func(part: Dictionary) -> bool: return bool(part.get("stud", false)) and bool(part["detail"])), "a studded jerkin gets rivet heads (%d)" % studs.size())
	check(studs.any(func(part: Dictionary) -> bool: return (part["at"] as Vector3).z < 0.0) and studs.any(func(part: Dictionary) -> bool: return (part["at"] as Vector3).z > 0.0), "studs front and back")
	check(not WornLook.studs_of(WornLook.parts_of("cap", 0.015)).is_empty() and not WornLook.studs_of(WornLook.parts_of("trousers", 0.015)).is_empty(), "a studded cap and trousers get studs too")
	var suit: Array = WornLook.parts_of(str(worn["ghillie_suit"]["builder"]), 0.03)
	check(suit.any(func(part: Dictionary) -> bool: return not bool(part["detail"]) and str(part["bone"]) == "chest" and (part["at"] as Vector3).z < -0.1), "the ghillie suit closes over the chest")
	check(suit.any(func(part: Dictionary) -> bool: return str(part["bone"]).begins_with("arm_")) and suit.filter(func(part: Dictionary) -> bool: return str(part["shape"]) == "cone").size() >= 30, "the ghillie suit covers the shoulders and hangs with tufts")

	if failures == 0:
		print("PASS test_stealth_gear")

	quit(1 if failures > 0 else 0)
