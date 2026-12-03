extends RefCounted

# Auto-make the missing part (Dave 25 Oct): pick the stone axe with no twine but with the fibre for it, and the craft queue makes the twine first.
# Shared by the server (which plans and queues) and the client (which shows "Makes 5 twine first" in the menu). Pure: it only reads.
#
# A plan is a list of steps in the order they run, each {"recipe", "count", "take", "deferred"}:
#   take      [[item, n per craft]] ingredients the pack holds now (the server removes them when it queues)
#   deferred  [[item, n per craft]] ingredients an earlier step makes (the server removes them when the step starts)
# Limits (Tyler): a recipe may not repeat along one chain, depth 4, 50 crafts in all, only consumed ingredients are made (never a kept tool,
# never something from a station you are away from). When more than one known recipe the stock affords makes a missing part, the first in
# recipe order is used (R-CRAFT-AUTO-PARTS, 3 Dec 2026; it was "nothing is guessed").

const MAX_DEPTH := 4
const MAX_CRAFTS := 50


# ctx: {"have": Callable(item number) -> count in the pack, "station_ok": Callable(recipe dict) -> bool, "free": bool (admin crafts any)}
# Returns {"ok", "steps", "msg", "ambiguous" (item number or 0), "made" ([[item, count]] the plan makes ahead of the target)}
static func plan(recipes, table, recipe_number: int, times: int, ctx: Dictionary) -> Dictionary:
	var state: Dictionary = {"reserved": {}, "steps": [], "crafts": 0, "msg": "", "ambiguous": 0, "made": {}}
	var ok: bool = _make(recipes, table, recipe_number, times, ctx, state, [], 0) and _settle(recipes, table, ctx, state)
	var made: Array = []

	for item in state["made"]:
		made.append([int(item), int(state["made"][item])])

	return {"ok": ok, "steps": state["steps"] if ok else [], "msg": "" if ok else str(state["msg"]), "ambiguous": int(state["ambiguous"]), "made": made if ok else []}


static func _free(ctx: Dictionary, state: Dictionary, item: int) -> int:
	return int((ctx["have"] as Callable).call(item)) - int(state["reserved"].get(item, 0))


static func _make(recipes, table, number: int, times: int, ctx: Dictionary, state: Dictionary, path: Array, depth: int) -> bool:
	var r: Dictionary = recipes.recipe(number)

	if r.is_empty():
		state["msg"] = "That cannot be made"
		return false

	if path.has(number) or depth > MAX_DEPTH:
		state["msg"] = "%s cannot be made: the steps go round in a circle or are too long" % str(r["name"])
		return false

	if int(state["crafts"]) + times > MAX_CRAFTS:
		state["msg"] = "That is too many to queue at once"
		return false

	# Kept tools are never made for you. A kept item only has to outlast the steps that run before this one (an ingredient the later
	# steps use is taken when they start, _settle), so the Stone that sharpens the Wooden spear may be the one the Stone spear then uses.
	for keep in r["keeps"]:
		if int((ctx["have"] as Callable).call(keep[0])) - _used_before(state, keep[0]) < keep[1]:
			state["msg"] = "You need a %s to make that" % table.sentence_name(keep[0])
			return false

	var take: Array = []
	var deferred: Array = []

	for need in r["needs"]:
		var total: int = int(need[1]) * times
		var free_now: int = _free(ctx, state, need[0])

		if free_now >= total:
			state["reserved"][need[0]] = int(state["reserved"].get(need[0], 0)) + total
			take.append([need[0], int(need[1])])
			continue

		# Short of this part: make the rest from what the pack holds. Held parts stay reserved for this craft.
		var short: int = total - maxi(free_now, 0)
		var makers: Array = _makers(recipes, need[0], ctx)

		if makers.is_empty():
			state["msg"] = "You do not have what that needs"
			return false

		state["reserved"][need[0]] = int(state["reserved"].get(need[0], 0)) + maxi(free_now, 0)
		var per_craft: int = 1
		var crafts: int = 0
		var winners: Array = []   # [maker number, state after planning it]
		var last_msg: String = "You do not have what that needs"

		for maker_number in makers:
			var maker: Dictionary = recipes.recipe(int(maker_number))
			var trial: Dictionary = state.duplicate(true)
			per_craft = maxi(int(maker["gives"][1]), 1)
			crafts = int(ceil(float(short) / float(per_craft)))

			if not ctx["free"] and not (ctx["station_ok"] as Callable).call(maker):
				last_msg = "%s needs a %s nearby" % [str(maker["name"]), str(maker.get("station", "bench")).replace("_", " ")]
				continue

			if _make(recipes, table, int(maker["number"]), crafts, ctx, trial, path + [number], depth + 1):
				winners.append([int(maker_number), trial, crafts, per_craft])
				break   # the first way the stock affords is the one used
			else:
				last_msg = str(trial["msg"])

		# Only the ways the stock can really afford count. Several: the first in recipe order (fibre Twine before bark twine and sinew cord), so a
		# chain lights whenever each step alone could be made (Dave 3 Dec 2026, his friend's Stone spear with bark lying near the fibre: "he can
		# make the twine, he can make the wooden spear. but it wont pre make them on his like it does on mine"; R-CRAFT-AUTO-PARTS). "ambiguous" is
		# kept at 0 for the callers.
		if winners.is_empty():
			state["msg"] = last_msg
			return false

		for key in ["reserved", "steps", "crafts", "made"]:
			state[key] = winners[0][1][key]

		crafts = int(winners[0][2])
		per_craft = int(winners[0][3])

		state["made"][need[0]] = int(state["made"].get(need[0], 0)) + crafts * per_craft
		state["reserved"][need[0]] = int(state["reserved"].get(need[0], 0)) + short   # the made parts are spoken for; any surplus stays in the pack
		deferred.append([need[0], int(need[1])])

	state["crafts"] = int(state["crafts"]) + times
	state["steps"].append({"recipe": number, "count": times, "take": take, "deferred": deferred})
	return true


# What the steps planned so far take from the pack: they all run before the step being planned now.
static func _used_before(state: Dictionary, item: int) -> int:
	var used: int = 0

	for step in state["steps"]:
		for need in step["take"]:
			if int(need[0]) == item:
				used += int(need[1]) * int(step["count"])

	return used


# The server takes every step's `take` when it queues, but a step that keeps an item needs it still in the pack when it runs. Dave 30 Nov 2026:
# the Stone spear with no Wooden spear failed, because the Stone the spear uses was taken at once and the Wooden spear made first then had no
# Stone to sharpen with. So an ingredient an earlier step keeps is taken when its own step starts (deferred), and the queue is then walked
# through once, in order, to be sure every step finds its parts and its kept tools. False (with the reason) when it would not.
static func _settle(recipes, table, ctx: Dictionary, state: Dictionary) -> bool:
	var kept: Dictionary = {}

	for step in state["steps"]:
		var take: Array = []

		for need in step["take"]:
			if kept.has(int(need[0])):
				step["deferred"].append(need)
			else:
				take.append(need)

		step["take"] = take

		for keep in recipes.recipe(int(step["recipe"]))["keeps"]:
			kept[int(keep[0])] = true

	var pack: Dictionary = {}   # item -> count as the queue runs, filled from ctx.have on first use

	for step in state["steps"]:
		for need in step["take"]:
			pack[int(need[0])] = _held(ctx, pack, int(need[0])) - int(need[1]) * int(step["count"])

	for step in state["steps"]:
		var r: Dictionary = recipes.recipe(int(step["recipe"]))

		for need in step["deferred"]:
			var left: int = _held(ctx, pack, int(need[0])) - int(need[1]) * int(step["count"])

			if left < 0:
				state["msg"] = "You do not have what that needs"
				return false

			pack[int(need[0])] = left

		for keep in r["keeps"]:
			if _held(ctx, pack, int(keep[0])) < int(keep[1]):
				state["msg"] = "You need a %s to make that" % table.sentence_name(keep[0])
				return false

		pack[int(r["gives"][0])] = _held(ctx, pack, int(r["gives"][0])) + int(r["gives"][1]) * int(step["count"])

	return true


static func _held(ctx: Dictionary, pack: Dictionary, item: int) -> int:
	return int(pack[item]) if pack.has(item) else int((ctx["have"] as Callable).call(item))


# Known recipes that make an item. More than one means the player has to say which.
static func _makers(recipes, item: int, ctx: Dictionary) -> Array:
	var out: Array = []

	for number in recipes.makers_of(item):
		var r: Dictionary = recipes.recipe(number)

		if (bool(r["known"]) or bool(ctx["free"]) or (ctx.has("known") and bool((ctx["known"] as Callable).call(r)))):
			out.append(number)

	return out
