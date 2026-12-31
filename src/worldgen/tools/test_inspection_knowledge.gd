extends SceneTree

# Plant knowledge (Dave 31 Dec 2026: "when I look at yarrow it says it s yarrow but when I lookk in my inventory it says might be something else.
# then when I try to make yarrow poultice it say you dont know what yarrow is"): a plant and its items are known together, and a wrong guess is
# put right by a later memory check.
#   godot --headless --path . --script res://src/worldgen/tools/test_inspection_knowledge.gd

const KnowledgeScript := preload("res://src/client/inspection_knowledge.gd")
const ItemTableScript := preload("res://src/shared/item_table.gd")
const ViewScript := preload("res://src/client/inventory_view.gd")
const TINDER_ID := 79        # data/tables/flora.json ids
const OAK_ID := 0
const MANGROVE_ID := 10

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _fresh():
	var k = KnowledgeScript.new()
	k.save_path = ""   # never touch this machine's notebook
	k._notebook = {}
	return k


func _init() -> void:
	var table = ItemTableScript.load_default()
	var yarrow: int = table.number_of("yarrow")
	var k = _fresh()
	k.link_yields(table.number_of)
	var plant: String = "f%d" % 57
	check(yarrow > 0 and k.links.get("i%d" % yarrow, []) == [plant], "the Yarrow item is linked to the one plant that yields it, flora %s (%s)" % [plant, str(k.links.get("i%d" % yarrow, []))])

	# The plant is known, the item had a wrong guess (the old notebook): the item is now known and the wrong guess is put right.
	k._notebook = {plant: {"state": "known"}, "i%d" % yarrow: {"state": "wrong", "guess": "Wild carrot"}}
	check(k.is_known("i%d" % yarrow), "knowing the yarrow plant knows the Yarrow item, so the poultice can be made")
	check(k.reveal("i%d" % yarrow, "Yarrow", 40, "horticulture", ["Wild carrot"]) == "Yarrow" and str(k._notebook["i%d" % yarrow]["state"]) == "known", "inspecting the item shows Yarrow and the wrong guess is gone")

	# An item only one plant yields knows that plant.
	k._notebook = {"i%d" % yarrow: {"state": "known"}}
	check(k.is_known(plant), "an item from one plant only knows that plant")

	# What a plant is picked for counts too (drops.json harvest_yield): the Tinder fungus plant gives the Tinder fungus item; oak and mangrove
	# both give Tanbark, so Tanbark gives neither away.
	var tinder: String = "i%d" % table.number_of("tinder_fungus")
	k._notebook = {"f%d" % TINDER_ID: {"state": "known"}}
	check(k.is_known(tinder), "knowing the Tinder fungus plant knows the Tinder fungus item it is picked for (%s)" % str(k.links.get(tinder, [])))
	k._notebook = {"i%d" % table.number_of("tannin_bark"): {"state": "known"}}
	check(not k.is_known("f%d" % OAK_ID) and not k.is_known("f%d" % MANGROVE_ID), "Tanbark from an oak or a mangrove gives neither tree away")

	# The look names a ripe yarrow from the item table ("Yarrow"): learn() keeps the plant, and with it the item, as known; the admin look does not.
	k._notebook = {"i%d" % yarrow: {"state": "wrong", "guess": "Wild carrot"}}
	k.learn(plant)
	check(k.is_known(plant) and k.is_known("i%d" % yarrow), "a ripe yarrow named by the look is learned, and the Yarrow item with it")
	var two = _fresh()
	two.link_yields(func(id: String) -> int: return {"leaves": 5, "roots": 6}.get(id, 0), [{"id": 3, "yields": ["leaves", "roots"]}])
	two._notebook = {"i5": {"state": "known"}}
	two.learn("f3")
	check(str(two._notebook.get("f3", {}).get("state", "")) == "known" and two.is_known("i6"), "a plant known only through its leaves, then learned by the look, knows its roots too")
	var a = _fresh()
	a.admin = true
	a.learn("f1")
	a.admin = false
	check(not a.is_known("f1"), "the admin look learns nothing")

	# A shared item does not give away every plant that yields it.
	var s = _fresh()
	s.link_yields(func(id: String) -> int: return 7 if id == "berries" else 0, [{"id": 1, "yields": ["berries"]}, {"id": 2, "yields": ["berries"]}])
	s._notebook = {"i7": {"state": "known"}}
	check(not s.is_known("f1") and not s.is_known("f2"), "berries known from two bushes: neither bush is known from them")
	s._notebook = {"f1": {"state": "known"}}
	check(s.is_known("i7"), "one bush known: its berries are known")

	# A wrong guess with no link: kept until the retry time, then the memory check is taken again and a pass puts it right.
	var w = _fresh()
	w._notebook = {"i9": {"state": "wrong", "guess": "Nightshade"}}
	w._unknown_until["i9"] = Time.get_ticks_msec() + 600000
	check(w.reveal("i9", "Sorrel", 100, "horticulture", ["Nightshade"]) == "Might be Nightshade", "inside the retry time the wrong guess stays")
	w._unknown_until["i9"] = 0
	check(w.reveal("i9", "Sorrel", 100, "horticulture", ["Nightshade"]) == "Sorrel" and w.is_known("i9"), "after it, a memory check that passes (100%) puts it right")
	w._notebook = {"i9": {"state": "wrong", "guess": "Nightshade"}}
	w._unknown_until["i9"] = 0
	w.stats["memory"] = -100
	check(w.reveal("i9", "Sorrel", 0, "horticulture", ["Nightshade"]) == "Might be Nightshade" and int(w._unknown_until["i9"]) > Time.get_ticks_msec(), "a failed check keeps the guess and waits the retry time again")
	# Crafting or using a herb takes the close look itself (inventory_view.close_look): a pass knows it, a fail shows "Unknown" and does not roll
	# again for a minute.
	var view = ViewScript.new()
	var c = _fresh()
	view.knowledge = c
	view.table = table   # setup() is not run headless
	var herb: int = table.number_of("yarrow")
	c.stats["memory"] = 100
	check(view.close_look(herb) == "" and c.is_known("i%d" % herb), "a close look that passes knows the Yarrow, so the craft goes on")
	c._notebook = {}
	c.stats["memory"] = -100
	c.stats["horticulture"] = 100   # the figure-out check always passes: "Unknown", never a wrong guess
	check(view.close_look(herb) == "Unknown" and not c.is_known("i%d" % herb), "a close look that fails says Unknown and refuses")
	c.stats["memory"] = 100
	check(view.close_look(herb) == "Unknown", "a second look inside the minute does not roll again")
	view.free()
	quit(1 if failures > 0 else 0)
