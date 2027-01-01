extends SceneTree

# NPC steps spread over the ticks (perf thread 1 Jan 2027): every NPC's step clock started at 0 and was reset together, so all town staff
# near a player planned on the same tick (10 Hz) and all far ones on one tick every 2 s (0.5 Hz). server_npcs._due gives each NPC its own
# offset. 40 staff on 60 ticks a second for 20 s, at 10 Hz, 3 Hz and 0.5 Hz, and after a change of hz:
#   - each NPC steps once per 1 / hz s (the count is right);
#   - no tick holds more than 1.5 times its even share (at least 2) of steps (they do not bunch).
#   godot --headless --path . --script res://src/worldgen/tools/test_npc_step_spread.gd      Prints "Test done: N pass, N fail".

const NpcsScript := preload("res://src/stream/server_npcs.gd")

const STAFF := 40
const TICK_S := 1.0 / 60.0
const RUN_S := 20.0

var passes: int = 0
var failures: int = 0


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
	else:
		failures += 1
		print("FAIL ", what)


func _initialize() -> void:
	var npcs = NpcsScript.new()
	var staff: Dictionary = {}

	for n in STAFF:
		staff["town_worker_%d" % n] = {}

	for hz in [10.0, 3.0, 0.5]:
		_run(npcs, staff, hz)

	print("Test done: %d pass, %d fail" % [passes, failures])
	quit(1 if failures > 0 else 0)


func _run(npcs, staff: Dictionary, hz: float) -> void:
	var total: int = 0
	var worst: int = 0
	var per: Dictionary = {}
	var ticks: int = int(RUN_S / TICK_S)

	for _k in ticks:
		npcs._t += TICK_S
		var this_tick: int = 0

		for id in staff:
			if npcs._due(staff[id], id, hz):
				this_tick += 1
				per[id] = int(per.get(id, 0)) + 1

		if _k > 0:   # the first tick after a change of hz steps everyone whose slot moved (as the old clock did)
			worst = maxi(worst, this_tick)
			total += this_tick

	var share: float = float(STAFF) * hz * TICK_S
	var want: int = int(RUN_S * hz)
	var counts_ok: bool = true

	for id in per:
		counts_ok = counts_ok and absi(int(per[id]) - want) <= 2

	check(counts_ok, "%.1f Hz: each NPC steps about %d times in %.0f s" % [hz, want, RUN_S])
	check(float(worst) <= maxf(1.5 * share, 2.0), "%.1f Hz: at most %.1f steps in one tick (worst %d, even share %.2f)" % [hz, maxf(1.5 * share, 2.0), worst, share])
