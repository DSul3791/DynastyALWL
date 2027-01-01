extends SceneTree

# World looks W7 (WORLD_LOOKS_PLAN.md 4.6): morning mist pockets (mist_pockets.gd) and cap clouds on lower summits (cap_cloud.gd).
#   godot --headless --path . --script res://src/worldgen/tools/test_mist_caps.gd      Prints "test_mist_caps: PASS" or the failures.

const MistPockets := preload("res://src/client/mist_pockets.gd")
const CapCloud := preload("res://src/client/cap_cloud.gd")
const FallMist := preload("res://src/client/fall_mist.gd")

var _failures: int = 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		print("FAIL ", what)


func _init() -> void:
	# A-1: full at dawn in calm clear air, gone by 20 degrees of sun, in wind, in rain, in fog weather (A-9) and in the evening.
	_check(MistPockets.strength_of(0.0, true, INF, 0.1, 0.0, 0.0) > 0.99, "full mist at sunrise, calm and dry")
	_check(MistPockets.strength_of(0.36, true, INF, 0.1, 0.0, 0.0) == 0.0, "gone with the sun 20 degrees up")
	_check(MistPockets.strength_of(0.0, false, INF, 0.1, 0.0, 0.0) == 0.0, "none at dusk (morning mist only)")
	_check(MistPockets.strength_of(-0.5, true, INF, 0.1, 0.0, 0.0) == 0.0, "none in the dead of night")
	_check(MistPockets.strength_of(0.0, true, INF, 0.4, 0.0, 0.0) == 0.0, "none in a wind over about 3 m/s")
	_check(MistPockets.strength_of(0.0, true, INF, 0.1, 0.3, 0.0) == 0.0, "none while it rains")
	_check(MistPockets.strength_of(0.0, true, INF, 0.1, 0.0, 0.5) == 0.0, "none in fog weather: the valley fog rules (A-9)")
	_check(MistPockets.strength_of(0.6, false, 30.0, 0.1, 0.0, 0.0) > 0.5, "some mist in the hour after rain, any time of day")
	_check(MistPockets.strength_of(0.6, false, 200.0, 0.1, 0.0, 0.0) == 0.0, "none a game hour after the rain")
	# Where: hollows (near the cold-air floor) and by fresh water; not on slopes above the floor, not the sea's edge at 0 m.
	_check(MistPockets.is_spot(12.0, 10.0, 0.0), "a hollow 2 m over the floor is a spot")
	_check(not MistPockets.is_spot(30.0, 10.0, 0.0), "a slope 20 m over the floor is not")
	_check(MistPockets.is_spot(30.0, 10.0, 0.8), "the edge of a river or lake is a spot")
	_check(not MistPockets.is_spot(0.2, 0.0, 0.0), "the sea shore at 0 m is not (sea fog is the weather's)")
	_check(not MistPockets.is_spot(12.0, NAN, 0.0), "no spot where the window is not known")
	var picked: Array = MistPockets.pick_patches([Vector3(60, 0, 0), Vector3(10, 0, 0), Vector3(200, 0, 0)], Vector3.ZERO)
	_check(picked == [Vector3(10, 0, 0), Vector3(60, 0, 0)], "pockets within reach are drawn, nearest first (%s)" % [picked])
	# A drawn pocket keeps its node when the order changes; a new one takes a freed node.
	var held: Array = MistPockets.assign([], [Vector3(1, 0, 0), Vector3(2, 0, 0)])
	var moved: Array = MistPockets.assign(held, [Vector3(2, 0.01, 0), Vector3(3, 0, 0)])   # a new ray put the height 1 cm off
	_check(held[1] == Vector3(2, 0, 0) and moved[1] == Vector3(2, 0, 0) and moved[0] == Vector3(3, 0, 0), "a pocket keeps its node; the freed node takes the new one (%s)" % [moved])
	# Shared (review of the W7 PR): a block's cells come in the same order for everyone, and two players near each other try the same blocks.
	_check(MistPockets.block_cells(Vector2i(812, 1064)) == MistPockets.block_cells(Vector2i(812, 1064)) and MistPockets.block_cells(Vector2i(812, 1064)).size() == MistPockets.CELLS * MistPockets.CELLS, "a block's cells have one fixed order")
	var a_blocks: Array = MistPockets.blocks_near(Vector3(52000, 0, 68000))
	var b_blocks: Array = MistPockets.blocks_near(Vector3(52040, 0, 68010))
	var shared: int = a_blocks.filter(func(blk): return b_blocks.has(blk)).size()
	_check(shared >= 15, "two players 40 m apart try mostly the same blocks (%d of %d)" % [shared, a_blocks.size()])
	# A-3: every tier the same puffs; A-2: thin.
	var source: String = (MistPockets as Script).source_code
	_check(not source.contains("set_quality") and MistPockets.PUFFS > 0, "the pockets take no quality: every tier draws the same")
	_check(FallMist.SHADER.contains("ALPHA = soft * soft * 0.07"), "each puff is at most 0.07 opacity (A-2: thin)")

	# A-4: a summit 600 m over the low ground round it takes a cap, at any height; far summits are measured from the sea.
	_check(CapCloud.takes_cap(Vector3(0, 1430, 0), -1.0), "the 1430 m starter peak takes a cap (it had none at 2000 m)")
	_check(not CapCloud.takes_cap(Vector3(0, 550, 0), -1.0), "a 550 m hill does not")
	_check(CapCloud.takes_cap(Vector3(0, 650, 0), -1.0), "a 650 m top: measured from the sea, the same for every player")
	_check(not CapCloud.takes_cap(Vector3(0, 1430, 0), 2000.0), "--cap-cloud=2000 keeps the old absolute rule for checks")
	# The weather: windy moist air gives a full cap with banner; a humid dawn or dusk a lens only; none at noon on a clear day.
	var windy: Vector2 = CapCloud.cap_want(0.7, 0.0, 0.0, 0.4, 0.8)
	_check(windy.x > 0.9 and windy.y > 0.99, "moist wind: full cap and banner (%s)" % windy)
	var dawn: Vector2 = CapCloud.cap_want(0.25, 0.0, 0.0, 0.05, 0.05)
	_check(dawn.x > 0.3 and dawn.x <= CapCloud.GOLDEN_SHARE and dawn.y < 0.01, "humid calm dawn: a lens, no banner (%s)" % dawn)
	_check(CapCloud.cap_want(0.25, 0.0, 0.0, 0.05, 0.8).x == 0.0, "none at noon in light cloud and calm")
	_check(CapCloud.cap_want(0.05, 0.0, 0.0, 0.05, 0.05).x == 0.0, "none at dawn in a dry, clear sky")
	# Shared: the puffs turn on the game clock, not this client's start.
	_check(CapCloud.SHADER.contains("mod(TIME + clock_offset, 3600.0)") and not CapCloud.SHADER.contains("float t = TIME"), "cap puffs use the shared clock")

	print("test_mist_caps: %s" % ("PASS" if _failures == 0 else "%d failures" % _failures))
	quit(1 if _failures > 0 else 0)
