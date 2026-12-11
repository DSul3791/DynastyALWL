extends RefCounted
# Creatures that talk (Dave 11 Dec 2026, R-CREATURE-DRAGON-TALK): the Gold and the Silver dragon are intelligent and good. They are not
# skittish: a player walking up is looked at and greeted, E opens the talk window (their dialogue files, their own deep voices), and a
# blow is scolded, never fought. Each is an animal (server_animals, animals.json "talker") and a body-less NPC of the same id
# (server_npcs.add_beast) that this moves with it, so the talk window works as for a person.

const HELLO_COOL_MS := 4000   # a scolding (or a hello) is not said again to the same player sooner than this

var npcs                     # ServerNpcs
var dialogue                 # ServerDialogue: beast_say
var peer_positions: Callable  # () -> Dictionary peer -> Vector3

var _near: Dictionary = {}    # "peer|id" -> true while that player is within greet_m (greeted once per walk-up)
var _said_ms: Dictionary = {} # "peer|id|kind" -> ticks msec of the last such line said unasked


# Adds a body-less NPC for each species row with a "talker".
func setup(species: Dictionary) -> void:
	for sp in species:
		var t: Dictionary = (species[sp] as Dictionary).get("talker", {})

		if not t.is_empty() and npcs != null:
			npcs.add_beast(str(t["id"]), str(t["name"]), str(t.get("voice", t["id"])), float(t.get("talk_m", 12.0)))


# Each step of a talking animal (server_animals._step): its NPC follows it, and a player who comes within greet_m of it awake is greeted
# ("hello"); asleep it says nothing (the Gold talks when woken from a nap: its dialogue file's "napping" root).
func seen(t: Dictionary, pos: Vector3, napping: bool, flying: bool = false) -> void:
	var id: String = str(t["id"])

	if npcs != null:
		npcs.place_beast(id, pos, napping, flying)

	if flying or not peer_positions.is_valid():   # in the air it greets nobody
		return

	var greet_m: float = float(t.get("greet_m", 25.0))
	var players: Dictionary = peer_positions.call()

	for peer in players:
		var at: Vector3 = players[peer]
		var key: String = "%d|%s" % [int(peer), id]
		var d: float = Vector2(at.x - pos.x, at.z - pos.z).length()

		if d > greet_m * 1.5:
			_near.erase(key)
		elif d <= greet_m and not _near.has(key):
			_near[key] = true

			if not napping:
				_say(int(peer), id, "hello")


# A player struck it (server_animals.damage): it scolds them sternly and fights nothing.
func struck(t: Dictionary, peer: int) -> void:
	if peer >= 0:
		_say(peer, str(t["id"]), "scold")


func _say(peer: int, id: String, kind: String) -> void:
	var key: String = "%d|%s|%s" % [peer, id, kind]
	var now: int = Time.get_ticks_msec()

	if dialogue == null or now - int(_said_ms.get(key, -100000)) < HELLO_COOL_MS:
		return

	_said_ms[key] = now
	dialogue.beast_say(peer, id, kind)


func peer_left(peer: int) -> void:
	for key in _near.keys():
		if str(key).begins_with("%d|" % peer):
			_near.erase(key)

	for key in _said_ms.keys():
		if str(key).begins_with("%d|" % peer):
			_said_ms.erase(key)
