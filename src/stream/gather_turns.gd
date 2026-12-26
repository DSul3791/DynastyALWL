extends RefCounted

# Hand-gathering searches in turn (Lane A #3113 420f4d7b: the smithy's builders stood still an hour with "fetch" stone set and no trip; one
# search a frame went to whoever asked first in the staff loop each frame, so a worker later in the loop could wait for ever).
# One _gather_hand search a frame, all towns, round robin: a worker asks, joins the queue, and searches when he is at its front. A worker who
# stopped asking (stale_ms) leaves the queue. The forage and road-clear searches (town_gatherer.gd) keep the town's frame mark (_find_frame), which this sets too.

const STALE_MS := 3000

static var _queue: Array = []
static var _asked: Dictionary = {}   # id -> msec of his last ask
static var _frame: int = -1


static func my_turn(town, id: String) -> bool:
	if int(town._find_frame) < 0:
		_frame = -1   # the town's frame mark cleared (a server start; a test's next pass): a new round
		_queue.clear()

	var now_ms: int = Time.get_ticks_msec()
	var frame: int = Engine.get_process_frames()
	_asked[id] = now_ms

	if not _queue.has(id):
		_queue.append(id)

	while not _queue.is_empty() and now_ms - int(_asked.get(_queue[0], -STALE_MS - 1)) > STALE_MS:
		_asked.erase(_queue[0])
		_queue.pop_front()   # he stopped asking (a trip found, another order): the next one

	if _frame == frame or _queue.is_empty() or str(_queue[0]) != id:
		return false

	_frame = frame
	town._find_frame = frame   # the forage and road-clear search waits for the next frame too
	_queue.pop_front()   # searches now; asks again at the back
	return true
