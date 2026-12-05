extends RefCounted

# What a server tells players before they join, and its password (docs/design/SERVER_PICK_PAGE.md). Set by whoever runs it in the store's
# server.json; every key is optional and a missing file is an open server with no name, as before:
#   {"name": "Hannibal's House", "message": "Bring an axe, the north woods are full.", "password": "typed here once"}
# A plain "password" is replaced at start by "password_salt" and "password_hash" (SHA256(salt + password)) and the file rewritten, so the
# password itself stays on disk only until the server first starts. Docker: the environment variable DYNASTY_SERVER_PASSWORD sets it
# instead (hashed in memory only, never written) and wins over the file; empty or unset leaves the file's setting. deploy/server/SERVER.md.
# The salt is kept in the file and reused (it is not secret), so a player's remembered password keeps working across restarts.
# A server.json that cannot be read stops the server (problem): it must never open a password server to everyone by a typo.
#
# Each player their own name and password (Dave 5 Dec 2026, R-JOIN-PLAYER-PASSWORDS): "players" in server.json, written by the server only:
#   "players_salt": hex, "players": {"slayervegeta": {"hash": SHA256(players_salt + name + "\n" + password) hex, "keys": [character keys]}}
# Whoever runs it adds, changes or removes players with a store file new_players.json, {"slayervegeta": "their password", "oldname": ""}
# ("" removes): read at start, merged in hashed, then deleted, so no password stays on disk. Any players at all and the server asks every
# joiner for a name and that player's password; the one server password is then not used. Names are not case sensitive, passwords are.
# "keys" are the character keys that player has joined with: a character belongs to the first player name it joins under, and no other
# name may play it (link_key). The players salt is its own, so changing the server password never breaks the players' passwords.

const ServerAuth := preload("res://src/shared/server_auth.gd")
const FILE := "server.json"
const NEW_PLAYERS_FILE := "new_players.json"
const PLAYER_NAME_MAX := 32
const ENV_PASSWORD := "DYNASTY_SERVER_PASSWORD"
const NAME_MAX := 48
const MESSAGE_MAX := 160

var server_name: String = ""
var message: String = ""
var salt: PackedByteArray = PackedByteArray()
var password_hash: PackedByteArray = PackedByteArray()   # empty: open
var players_salt: PackedByteArray = PackedByteArray()
var players: Dictionary = {}                             # name (lower case) -> {"hash": hex, "keys": [character keys]}; empty: no player names
var note: String = ""                                    # one line for the start log (never the password)
var problem: String = ""                                 # not empty: the server must not start (says why)
var _path: String = ""
var _data: Dictionary = {}


func load_from(store_dir: String) -> void:
	var path: String = store_dir.path_join(FILE)
	var data: Dictionary = {}

	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))

		if not parsed is Dictionary:
			problem = "%s is not readable JSON. Fix it (or remove it for an open server with no name) and start again." % path
			return

		data = parsed

	_path = path
	_load_players(store_dir, data)

	if problem != "":
		return

	server_name = str(data.get("name", "")).strip_edges().left(NAME_MAX)
	message = str(data.get("message", "")).strip_edges().left(MESSAGE_MAX)
	var kept_salt: PackedByteArray = str(data.get("password_salt", "")).hex_decode()

	if kept_salt.size() < 16:
		kept_salt = Crypto.new().generate_random_bytes(16)

	if str(data.get("password", "")) != "":
		salt = Crypto.new().generate_random_bytes(16)   # a new password gets a new salt: players' remembered old one is quietly ignored
		password_hash = ServerAuth.hash_password(salt, str(data["password"]))
		data.erase("password")
		data["password_salt"] = salt.hex_encode()
		data["password_hash"] = password_hash.hex_encode()
		kept_salt = salt
		var written: String = _write(path, data)
		note += written if written != "" else "the password in server.json is now stored hashed. "
	elif str(data.get("password_hash", "")) != "":
		if str(data.get("password_salt", "")).hex_decode().size() < 16 or str(data["password_hash"]).hex_decode().size() != 32:
			problem = "%s has a password_hash without a usable password_salt. Put the password back as \"password\" (it is hashed again at start) and start again." % path
			return

		salt = kept_salt
		password_hash = str(data["password_hash"]).hex_decode()

	if OS.get_environment(ENV_PASSWORD) != "":
		salt = kept_salt
		password_hash = ServerAuth.hash_password(salt, OS.get_environment(ENV_PASSWORD))
		note += "password from %s. " % ENV_PASSWORD

		if str(data.get("password_salt", "")) != salt.hex_encode():
			data["password_salt"] = salt.hex_encode()
			note += _write(path, data)

	_data = data

	if not players.is_empty():
		note += "password: each player's own (%d players)%s" % [players.size(), "; the server password is not used" if not password_hash.is_empty() else ""]
	else:
		note += "password: %s" % ("on" if not password_hash.is_empty() else "off")


func locked() -> bool:
	return not password_hash.is_empty() or not players.is_empty()


# The players list from server.json, with new_players.json merged in (and deleted). Any plain password is hashed and the file rewritten.
func _load_players(store_dir: String, data: Dictionary) -> void:
	var listed: Variant = data.get("players", {})

	if not listed is Dictionary:
		problem = "%s: \"players\" must be a list of names, {\"name\": ...}. Fix it and start again." % _path
		return

	players_salt = str(data.get("players_salt", "")).hex_decode()

	if players_salt.size() < 16 and (listed as Dictionary).values().any(func(row: Variant) -> bool: return row is Dictionary):
		problem = "%s has hashed players without a usable players_salt: give each player's password again in %s and start again." % [_path, NEW_PLAYERS_FILE]
		return

	if players_salt.size() < 16:
		players_salt = Crypto.new().generate_random_bytes(16)

	var changed: bool = false
	var new_path: String = store_dir.path_join(NEW_PLAYERS_FILE)
	var adding: Dictionary = {}

	if FileAccess.file_exists(new_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(new_path))

		if not parsed is Dictionary:
			problem = "%s is not readable JSON: {\"name\": \"password\", ...}. Fix it and start again." % new_path
			return

		adding = parsed

	var rows: Array = []   # [file, raw name, row]: server.json's rows first, then new_players.json's over them

	for raw_name in (listed as Dictionary).keys():
		rows.append([_path, raw_name, (listed as Dictionary)[raw_name]])

	for raw_name in adding.keys():
		rows.append([new_path, raw_name, adding[raw_name]])

	for entry in rows:
		var row: Variant = entry[2]
		var name: String = player_name(str(entry[1]))

		if name == "":
			problem = "%s: \"%s\" is not a usable player name (1 to %d letters, numbers, - or _). Fix it and start again." % [entry[0], str(entry[1]).left(40), PLAYER_NAME_MAX]
			return

		var kept: Dictionary = players.get(name, {"hash": "", "keys": []})

		if row is String and str(row) == "":
			players.erase(name)
			changed = true
			continue

		if row is String:
			kept["hash"] = ServerAuth.player_hash_of(players_salt, name, str(row)).hex_encode()
			changed = true
		elif row is Dictionary and str((row as Dictionary).get("hash", "")).hex_decode().size() == 32:
			kept["hash"] = str(row["hash"])
			kept["keys"] = ((row as Dictionary).get("keys", []) as Array).map(func(k: Variant) -> String: return str(k)) if (row as Dictionary).get("keys", []) is Array else []
		else:
			problem = "%s: player \"%s\" has no usable password. Give it as {\"%s\": \"the password\"} in %s and start again." % [entry[0], name, name, NEW_PLAYERS_FILE]
			return

		players[name] = kept

	if not players.is_empty() and str(data.get("players_salt", "")) != players_salt.hex_encode():
		changed = true   # a new players salt is kept with the first players (an open server's file is never rewritten for it)

	if not changed:
		return

	data["players_salt"] = players_salt.hex_encode()
	data["players"] = players
	var written: String = _write(_path, data)

	if written != "":
		note += written
		return   # new_players.json stays for the next start

	if adding.size() > 0:
		note += "%d players added or changed from %s. " % [adding.size(), NEW_PLAYERS_FILE]
		DirAccess.remove_absolute(new_path)


# A typed name as the server keys it: trimmed, lower case; "" when it is not a usable name.
static func player_name(typed: String) -> String:
	var name: String = typed.strip_edges().to_lower()

	if name.length() < 1 or name.length() > PLAYER_NAME_MAX:
		return ""

	for ch in name:
		if not (ch >= "0" and ch <= "9") and not (ch >= "a" and ch <= "z") and ch != "-" and ch != "_":
			return ""

	return name


func player_hash(name: String) -> PackedByteArray:
	return str((players.get(name, {}) as Dictionary).get("hash", "")).hex_decode()


# A character key joining under player `name`. True: it is theirs (bound to them now if new). False: another player's character.
func link_key(name: String, key: String) -> bool:
	for other in players.keys():
		if ((players[other] as Dictionary).get("keys", []) as Array).has(key):
			return other == name

	if not players.has(name):
		return false

	(players[name]["keys"] as Array).append(key)
	_data["players"] = players
	var written: String = _write(_path, _data)

	if written != "":
		push_warning("Server settings: " + written)   # bound in memory for this run; the next start binds it again at its first join

	return true


# Writes beside the file and renames over it, so a stop mid-write never leaves half a file. Returns "" or a note for the log.
func _write(path: String, data: Dictionary) -> String:
	var temp: String = path + ".new"
	var file: FileAccess = FileAccess.open(temp, FileAccess.WRITE)

	if file == null:
		return "could not rewrite server.json (%s). " % error_string(FileAccess.get_open_error())

	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	var error: int = DirAccess.rename_absolute(temp, path)
	return "" if error == OK else "could not rewrite server.json (%s). " % error_string(error)
