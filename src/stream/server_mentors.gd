extends RefCounted

# Mentor and apprentice (docs/design/SKILL_TRAINING.md "Mentors", coordinator for Dave 22 Dec 2026; picks open to Dave). A player who
# practises a skill within NEAR_M of another character who works the same skill now (a counted practice in the last WORKING_S) and stands at
# least the apprentice's class cap + teacher_margin (skills.json) learns faster: BOOST x the practice, and a mentored gain counts CAP_SHARE
# toward the day cap. The mentor gets MENTOR_SHARE of what the same work would teach them, by their own rules (own day cap, own slow-down).
# No button and no saved data. A mentor never trains: trainers keep the class gates at 24, 49 and 74 (R-SKILLS). No boost close to the gate
# (under cap - slow_last only) and none for the body skills, the Athleticism family with Fighting (walking, treading water or blows are not
# taught by watching, and two players idling together must not farm it). Server only; server_items.practice calls it.
# Static: server_items keeps the notice times (a RefCounted pair would hold each other).

const SkillWeb := preload("res://src/shared/skill_web.gd")
const NEAR_M := 8.0            # you learn by watching hands at work, a few steps off
const WORKING_S := 60.0        # a mentor standing idle teaches nothing
const BOOST := 1.5             # a master's eye shows the right cut: fewer wasted tries
const CAP_SHARE := 2.0 / 3.0   # a good teacher keeps the work fresh: at most 1.5 x the units on a capped evening
const MENTOR_SHARE := 0.2      # explaining a craft makes you think about it; small, so it never beats real work
const NOTICE_GAP_S := 14400.0  # game seconds (10 real minutes at 24 x) between two notices for the same pair


# The best mentor for `peer` practising `skill` now (its peer), or -1. `items` is server_items.
static func mentor_of(items, peer: int, skill: String) -> int:
	var cfg: Dictionary = items._skills_cfg
	var system: Dictionary = cfg.get("system", {})

	if skill == "athletics" or SkillWeb.ancestors(cfg, skill).has("athletics"):
		return -1   # the body skills: Athleticism, Jumping, Swimming and all of Fighting

	var key: String = str(items._peer_key.get(peer, ""))
	var here: Variant = items.position_of(peer)

	if key == "" or here == null:
		return -1

	var records: Dictionary = items._skill_records(peer)
	var cap: int = SkillWeb.cap_of(cfg, skill, records)

	if SkillWeb.effective(cfg, skill, records) >= float(cap - int(system.get("slow_last", 6))):
		return -1   # close to the gate: it slows there anyway, and a trainer is the answer

	var need: float = float(cap + int(system.get("teacher_margin", 10)))
	var now_ms: int = Time.get_ticks_msec()
	var best: int = -1
	var best_v: float = -1.0

	for other in items._peer_key:
		var other_key: String = str(items._peer_key[other])

		if int(other) == peer or other_key == key or not items._characters.has(other_key):
			continue

		var there: Variant = items.position_of(int(other))

		if there == null or not ((there as Vector3).distance_to(here as Vector3) <= NEAR_M) or not _working(items, int(other), skill, now_ms):   # a NaN position is never near
			continue

		var v: float = SkillWeb.effective(cfg, skill, items._skill_records(int(other)))

		if v >= need and v > best_v:
			best = int(other)
			best_v = v

	return best


# True when `peer` had a counted practice of `skill` in the last WORKING_S (its own key, or an action's own "skill:action" key).
static func _working(items, peer: int, skill: String, now_ms: int) -> bool:
	var last: Dictionary = items._last_practice.get(peer, {})

	for gate in last:
		if (str(gate) == skill or str(gate).begins_with(skill + ":")) and float(now_ms - int(last[gate])) <= WORKING_S * 1000.0:
			return true

	return false


# After a mentored practice of `skill` at the work's own difficulty `base` (before food, rest and the boost): the mentor's share, by the
# mentor's own food and rest, and the notices to both (one each per NOTICE_GAP_S game seconds for the pair). `told` is server_items' record.
static func credit(items, mentor: int, apprentice: int, skill: String, base: float, now_s: float, told: Dictionary) -> void:
	var cfg: Dictionary = items._skills_cfg
	var system: Dictionary = cfg.get("system", {})
	var records: Dictionary = items._skill_records(mentor)
	var share: float = MENTOR_SHARE * float(system.get("specific_share", 0.8))
	var d: float = base * items.skill_xp_mult(mentor)

	if base >= float(system.get("trivial_below", 0.2)):
		d = maxf(d, float(system.get("trivial_below", 0.2)))   # as practice(): a dessert never makes real work trivial

	if SkillWeb.gain(cfg, skill, items.attributes_of(mentor), records, d, now_s, share) > 0.0:
		items._dirty = true
		items._sync_skills(mentor, false)

	var pair: String = "%s>%s" % [str(items._peer_key.get(mentor, "")), str(items._peer_key.get(apprentice, ""))]

	if now_s - float(told.get(pair, -1.0e12)) < NOTICE_GAP_S or not items.send_notice.is_valid():
		return

	told[pair] = now_s
	items.send_notice.call(apprentice, "You learn from watching %s work." % _name(items, mentor))
	items.send_notice.call(mentor, "%s learns from your work." % _name(items, apprentice))


static func _name(items, peer: int) -> String:
	var got: String = str(items.maker_name.call(peer)) if items.maker_name.is_valid() else ""   # the character's name (server scene)
	return got if got != "" else "another player"
