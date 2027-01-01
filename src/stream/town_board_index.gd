extends RefCounted

# The board index for ServerTown.take_order (lane2/perf/NPC_SCALE_AND_LONG_RUN.md A1). A grown board is mostly done orders, and each plan
# walked all of them twice: once for the done list, once in _take_order. With 40 staff that cost grows as staff x board.
# rows: the orders not done, and the done ones that still list a worker, in board order (so the pick keeps its tie order).
# by_id: order id -> the order itself. _done reads its state now, so an order done or reopened later in the frame counts at once.
# Live (town.board_index_on, set by terrain_server) the index is kept for one frame a town. In tests it is made again each call (exact).
# A new or replaced job list makes it again at once (the list's size and identity). An order reopened later in the same frame joins rows
# on the next frame: one frame late, never a wrong pick.


static func of(town, t: Dictionary) -> Dictionary:
	var jobs: Array = t.get("jobs", [])
	var tid: String = str(t.get("id", ""))
	var frame: int = Engine.get_process_frames()
	var kept: Dictionary = town._board_index.get(tid, {})

	if town.board_index_on and int(kept.get("frame", -1)) == frame and int(kept.get("n", -1)) == jobs.size() and is_same(kept.get("jobs"), jobs):
		return kept

	var rows: Array = []
	var by_id: Dictionary = {}

	for job in jobs:
		town._order_ready(job)
		by_id[str(job.get("id", ""))] = job

		if str(job["state"]) != "done" or not (job["workers"] as Array).is_empty():
			rows.append(job)

	kept = {"frame": frame, "n": jobs.size(), "jobs": jobs, "rows": rows, "by_id": by_id}

	if town.board_index_on:
		town._board_index[tid] = kept

	return kept
