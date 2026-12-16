extends SceneTree

# Server passwords and the status reply (docs/design/SERVER_PICK_PAGE.md): server_auth.gd's join handshake between a real ENet server and client
# in this one process (open server, right password, three wrong tries, the guard), server_settings.gd turning a typed password into a salted
# hash (and DYNASTY_SERVER_PASSWORD), and the block line's STATUS answer. No game world is loaded; ports 7700-7899.
#   godot --headless --path . --script res://src/worldgen/tools/test_server_auth.gd

const ServerAuth := preload("res://src/shared/server_auth.gd")
const ServerSettings := preload("res://src/stream/server_settings.gd")
const BlockLinkServer := preload("res://src/stream/block_link_server.gd")
const Net := preload("res://src/stream/terrain_net.gd")

var failures: int = 0
var port: int = 7700 + randi() % 150


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


# One join: a server (open when password is "") and a client that answers each ask from `answers` in turn. Returns what happened.
# Both sides speak protocol `server_protocol` / `client_protocol` (server_auth.gd 161; 0 is the handshake from before 161, as a 9257 build).
# `session`: the client's session_address (a game joining that server; "" as a bot or a test with no address).
# `name`: the player name typed with each answer on a server where each player has their own password (174); "" for none.
func join(password: String, answers: Array, server_auth = null, server_protocol: int = Net.PROTOCOL_VERSION, client_protocol: int = Net.PROTOCOL_VERSION, session: String = "", name: String = "") -> Dictionary:
	port += 1
	var server_mp: SceneMultiplayer = SceneMultiplayer.new()
	var client_mp: SceneMultiplayer = SceneMultiplayer.new()
	var server_peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var client_peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var result: Dictionary = {"connected": false, "asked": [], "refused": "", "accepted": "", "outdated": "", "heard": false, "kept_wrong": false, "named": false, "signed_in": ""}

	if server_auth == null:
		server_auth = ServerAuth.new()

	if password != "" and server_auth.password_hash.is_empty():
		server_auth.salt = Crypto.new().generate_random_bytes(16)
		server_auth.password_hash = ServerAuth.hash_password(server_auth.salt, password)

	server_auth.address_of = func(_peer: int) -> String: return "127.0.0.1"
	server_auth.protocol = server_protocol
	var client_auth = ServerAuth.new()
	client_auth.protocol = client_protocol
	client_auth.session_address = session
	client_auth.outdated.connect(func(text: String) -> void: result["outdated"] = text)
	client_auth.password_needed.connect(func(left: int, wrong: bool) -> void:
		result["asked"].append([left, wrong])
		result["kept_wrong"] = client_auth.kept_was_wrong
		var index: int = result["asked"].size() - 1

		if index < answers.size():
			client_auth.submit(str(answers[index]), true, name)
		result["named"] = client_auth.named)
	client_auth.refused.connect(func(reason: String) -> void: result["refused"] = reason)
	client_auth.accepted.connect(func(_salt: String, hash_hex: String) -> void: result["accepted"] = hash_hex)
	server_auth.attach_server(server_mp)
	client_auth.attach_client(client_mp)
	server_mp.peer_connected.connect(func(_peer: int) -> void: result["connected"] = true)
	server_peer.create_server(port, 4)
	server_mp.multiplayer_peer = server_peer
	client_peer.create_client("127.0.0.1", port)
	client_mp.multiplayer_peer = client_peer

	for i in 600:   # a few seconds (headless frames are fast)
		server_mp.poll()
		client_mp.poll()
		await process_frame

		if result["connected"] or result["refused"] != "" or result["outdated"] != "" or (result["asked"].size() > answers.size()):
			break

	for i in 90:    # let a drop arrive
		server_mp.poll()
		client_mp.poll()
		await process_frame

	result["heard"] = client_auth.heard
	result["signed_in"] = server_auth.name_of(server_mp.get_peers()[0]) if not server_mp.get_peers().is_empty() else ""
	client_peer.close()
	server_peer.close()
	return result


func _initialize() -> void:
	var salt: PackedByteArray = "00112233445566778899aabbccddeeff".hex_decode()
	var key: PackedByteArray = ServerAuth.hash_password(salt, "Hannibal")
	check(key.size() == 32 and key == ServerAuth.hash_password(salt, "Hannibal"), "the hash is SHA-256 and the same each time")
	check(key != ServerAuth.hash_password(salt, "hannibal"), "case matters (Caps Lock)")
	check(ServerAuth.proof_of(key, "01".hex_decode()) != ServerAuth.proof_of(key, "02".hex_decode()), "a new one-time number gives a new proof")

	var open: Dictionary = await join("", [])
	check(open["connected"] and open["asked"].is_empty(), "an open server lets the client in without asking")
	var right: Dictionary = await join("Hannibal", ["Hannibal"])
	check(right["connected"] and right["asked"] == [[3, false]], "a password server asks once, and the right password gets in")
	check(right["accepted"] != "", "the accepted password's hash is handed back to remember")
	var second: Dictionary = await join("Hannibal", ["hannibal", "Hannibal"])
	check(second["connected"] and second["asked"] == [[3, false], [2, true]], "a wrong try says so with 2 left, then the right one gets in")
	var guard = ServerAuth.new()
	var three: Dictionary = await join("Hannibal", ["a", "b", "c"], guard)
	check(not three["connected"] and three["refused"] == "wrong" and three["asked"].size() == 3, "three wrong tries: refused, the client is told")
	var fourth: Dictionary = await join("", ["d", "e", "f"], guard)
	check(not fourth["connected"] and fourth["refused"] == "busy" and fourth["asked"].size() == 2, "the fifth wrong from one address within a minute: refused (busy)")
	var fifth: Dictionary = await join("", [], guard)
	check(not fifth["connected"] and fifth["refused"] == "busy" and fifth["asked"].is_empty(), "the next join from that address is refused at once, before any ask")

	# R-JOIN-PASSWORD-ONCE (Dave 25 Nov 2026: "it should only ever ask once"): a typed password answers by itself on every new connection.
	# Each join below is a fresh client, as after a dropped join and Retry (the scene reloads) or a re-join.
	var address: String = "127.0.0.1:%d" % port
	ServerAuth.session_forget(address)
	var host = ServerAuth.new()
	var typed: Dictionary = await join("Hannibal", ["Hannibal"], host, Net.PROTOCOL_VERSION, Net.PROTOCOL_VERSION, address)
	check(typed["connected"] and typed["asked"] == [[3, false]], "the first join asks once and gets in")
	var retry: Dictionary = await join("", [], host, Net.PROTOCOL_VERSION, Net.PROTOCOL_VERSION, address)
	check(retry["connected"] and retry["asked"].is_empty(), "after the connection drops, Retry gets in without asking again")
	var third: Dictionary = await join("", [], host, Net.PROTOCOL_VERSION, Net.PROTOCOL_VERSION, address)
	check(third["connected"] and third["asked"].is_empty(), "and so does every try after that")
	check(ServerAuth.session_keeps(address), "a ticked Remember is carried to the next connection")
	var wrong_first: Dictionary = await join("", ["hannibal"], host, Net.PROTOCOL_VERSION, Net.PROTOCOL_VERSION, "127.0.0.1:1")
	check(wrong_first["asked"] == [[3, false], [2, true]] and ServerAuth.session_key("127.0.0.1:1", host.salt.hex_encode()) == "", "a typed password the server calls wrong is not kept")
	var changed = ServerAuth.new()
	changed.salt = host.salt
	changed.password_hash = ServerAuth.hash_password(host.salt, "Carthage")   # the server's password changed while the game was running
	var stale: Dictionary = await join("", ["Carthage"], changed, Net.PROTOCOL_VERSION, Net.PROTOCOL_VERSION, address)
	check(stale["connected"] and stale["asked"] == [[2, true]], "a kept password the server calls wrong: the box asks then, the only other time")
	check(stale["kept_wrong"], "and the box says the saved password no longer works, not that the player typed it wrong")
	ServerAuth.session_remember(address, host.salt.hex_encode(), ServerAuth.hash_password(host.salt, "Hannibal").hex_encode(), false)
	var guarded = ServerAuth.new()
	guarded.salt = host.salt
	guarded.password_hash = changed.password_hash
	var now: int = Time.get_ticks_msec()
	guarded._fails["127.0.0.1"] = [now, now, now, now]   # four wrong from this address this minute: the kept key's wrong proof is the fifth
	var busy: Dictionary = await join("", [], guarded, Net.PROTOCOL_VERSION, Net.PROTOCOL_VERSION, address)
	check(busy["refused"] == "busy" and busy["asked"].is_empty() and ServerAuth.session_key(address, host.salt.hex_encode()) == "", "a kept key the guard refuses (busy) is not kept: it would burn a try after the wait too")
	var bot: Dictionary = await join("", [], host, Net.PROTOCOL_VERSION, Net.PROTOCOL_VERSION, "")
	check(not bot["connected"] and bot["asked"] == [[3, false]], "a client with no address keeps nothing")
	ServerAuth.session_forget(address)
	ServerAuth.session_forget("127.0.0.1:1")
	var client_code: String = FileAccess.get_file_as_string("res://scenes/terrain_client/terrain_client.gd")
	check(client_code.contains("_auth.session_address = ") and client_code.contains("_auth.submit(typed, keep, player)"), "the game gives its server address to the handshake")

	# Protocol 161: a game and a server of different versions say so at the first word, before any call either would misread (a build 9257
	# client on a newer server, 23 Nov 2026: every call landed on the wrong method and the player was never told).
	var p: int = Net.PROTOCOL_VERSION
	var older: Dictionary = await join("", [], null, p, p - 1)
	check(not older["connected"] and older["outdated"].contains("older than the server") and older["outdated"].contains("it updates itself"), "an older game on this server: not let in, told to restart so it updates itself (%s)" % older["outdated"].replace("\n", " "))
	var newer: Dictionary = await join("Hannibal", [], null, p, p + 1)
	check(not newer["connected"] and newer["outdated"].contains("newer than the server") and newer["asked"].is_empty(), "a newer game: told the server is not updated yet, never asked for a password")
	var before: Dictionary = await join("", [], null, p, 0)
	check(not before["connected"] and not before["heard"], "a game from before 161 (no hi) hears nothing: its own wait says the server runs another build")
	var old_server: Dictionary = await join("", [], null, 0, p)
	check(not old_server["connected"] and old_server["outdated"].contains("newer than the server") and old_server["outdated"].contains("before version 161"), "this game on a server from before 161: told the server is older")
	var locked_old: Dictionary = await join("Hannibal", [], null, 0, p)
	check(not locked_old["connected"] and locked_old["outdated"] != "" and locked_old["asked"].is_empty(), "and never asked for that older server's password")
	check(not ServerAuth.outdated_text(150, 161).contains("new world") and not ServerAuth.outdated_text(150, 161).contains("kept"), "the update words promise neither a new world nor a kept one: Dave picks Keep or Fresh for each release (R-RELEASE-CLEAN, QA #13)")
	for path in ["res://scenes/terrain_client/terrain_client.gd", "res://scenes/bot/bot_main.gd"]:   # every client that joins says its protocol (gate review: the bots were left out)
		var code: String = FileAccess.get_file_as_string(path)
		check(code.contains("attach_client") and code.contains("_auth.protocol = NetScript.PROTOCOL_VERSION"), "%s says its protocol in the handshake" % path.get_file())

	var hello_old: Dictionary = await join("", [], null, 0, 0)
	check(hello_old["connected"], "the handshake from before 161 still works between two old sides (the tests above use it)")

	var dir: String = OS.get_cache_dir().path_join("dynasty_test_auth_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	var file: FileAccess = FileAccess.open(dir.path_join("server.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"name": "Hannibal's House", "message": "Bring an axe.", "password": "Hannibal"}))
	file.close()
	OS.unset_environment(ServerSettings.ENV_PASSWORD)
	var settings = ServerSettings.new()
	settings.load_from(dir)
	var written: String = FileAccess.get_file_as_string(dir.path_join("server.json"))
	check(settings.server_name == "Hannibal's House" and settings.message == "Bring an axe.", "the name and message are read")
	check(settings.locked() and not written.contains("\"Hannibal\"") and written.contains("password_hash"), "a typed password is replaced on disk by its salted hash")
	check(settings.password_hash == ServerAuth.hash_password(settings.salt, "Hannibal"), "the stored hash checks the same password")
	var again = ServerSettings.new()
	again.load_from(dir)
	check(again.password_hash == settings.password_hash and again.salt == settings.salt, "the next start reads the hash back")
	OS.set_environment(ServerSettings.ENV_PASSWORD, "FromDocker")
	var docker = ServerSettings.new()
	docker.load_from(dir)
	check(docker.password_hash == ServerAuth.hash_password(docker.salt, "FromDocker"), "DYNASTY_SERVER_PASSWORD wins over the file")
	var restart = ServerSettings.new()
	OS.set_environment(ServerSettings.ENV_PASSWORD, "FromDocker")
	restart.load_from(dir)
	check(restart.salt == docker.salt and restart.password_hash == docker.password_hash, "the same Docker password after a restart keeps its salt (remembered passwords keep working)")
	OS.unset_environment(ServerSettings.ENV_PASSWORD)
	var broken: FileAccess = FileAccess.open(dir.path_join("server.json"), FileAccess.WRITE)
	broken.store_string("{\"password\": \"x\",")
	broken.close()
	var typo = ServerSettings.new()
	typo.load_from(dir)
	check(typo.problem != "", "an unreadable server.json stops the server instead of opening it to everyone")
	DirAccess.remove_absolute(dir.path_join("server.json"))
	var none = ServerSettings.new()
	none.load_from(dir)
	check(not none.locked() and none.server_name == "", "no server.json: an open server with no name, as before")
	DirAccess.remove_absolute(dir)

	# Each player their own name and password (protocol 174, Dave 5 Dec 2026, R-JOIN-PLAYER-PASSWORDS).
	var players_dir: String = OS.get_cache_dir().path_join("dynasty_test_players_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(players_dir)
	var players_file: FileAccess = FileAccess.open(players_dir.path_join("server.json"), FileAccess.WRITE)
	players_file.store_string(JSON.stringify({"name": "Hannibal's House", "password": "Shared"}))
	players_file.close()
	var adding: FileAccess = FileAccess.open(players_dir.path_join(ServerSettings.NEW_PLAYERS_FILE), FileAccess.WRITE)
	adding.store_string(JSON.stringify({"Slayer": "Sword1", "mojo": "Kitten2"}))
	adding.close()
	var roster = ServerSettings.new()
	roster.load_from(players_dir)
	var roster_disk: String = FileAccess.get_file_as_string(players_dir.path_join("server.json"))
	check(roster.problem == "" and roster.players.size() == 2 and roster.locked(), "new_players.json adds two players")
	check(not FileAccess.file_exists(players_dir.path_join(ServerSettings.NEW_PLAYERS_FILE)) and not roster_disk.contains("Sword1") and roster_disk.contains("players_salt"), "and is deleted; only hashes stay on disk")
	check(roster.player_hash("slayer") == ServerAuth.player_hash_of(roster.players_salt, "Slayer", "Sword1"), "names are not case sensitive; the stored hash checks the password")
	check(ServerAuth.player_hash_of(roster.players_salt, "slayer", "Same") != ServerAuth.player_hash_of(roster.players_salt, "mojo", "Same"), "two players with one password still have different keys")
	var server_side = ServerAuth.new()
	server_side.salt = roster.players_salt
	server_side.player_hash = Callable(roster, "player_hash")
	var named_in: Dictionary = await join("", ["Sword1"], server_side, Net.PROTOCOL_VERSION, Net.PROTOCOL_VERSION, "", "Slayer")
	check(named_in["connected"] and named_in["named"] and named_in["signed_in"] == "slayer", "the right name and password get in, signed in as that player")
	var other_pass: Dictionary = await join("", ["Kitten2", "Sword1"], server_side, Net.PROTOCOL_VERSION, Net.PROTOCOL_VERSION, "", "Slayer")
	check(other_pass["connected"] and other_pass["asked"] == [[3, false], [2, true]], "another player's password is wrong for this name")
	var nobody: Dictionary = await join("", ["Sword1"], ServerAuth.new(), Net.PROTOCOL_VERSION, Net.PROTOCOL_VERSION, "", "")
	check(nobody["connected"] and not nobody["named"], "an open server still asks nothing")
	var stranger = ServerAuth.new()
	stranger.salt = roster.players_salt
	stranger.player_hash = Callable(roster, "player_hash")
	var unknown: Dictionary = await join("", ["Sword1", "Sword1", "Sword1"], stranger, Net.PROTOCOL_VERSION, Net.PROTOCOL_VERSION, "", "nobody")
	check(not unknown["connected"] and unknown["refused"] == "wrong", "an unknown name is refused exactly like a wrong password")
	check(roster.link_key("slayer", "key-one-aaaa") and roster.link_key("slayer", "key-one-aaaa"), "a character key joins under its player, again and again")
	check(not roster.link_key("mojo", "key-one-aaaa") and roster.link_key("mojo", "key-two-bbbb"), "another player cannot play that character, but makes their own")
	var reread = ServerSettings.new()
	reread.load_from(players_dir)
	check(not reread.link_key("mojo", "key-one-aaaa") and reread.player_hash("slayer") == roster.player_hash("slayer"), "the owners and hashes are kept over a restart")
	var change: FileAccess = FileAccess.open(players_dir.path_join(ServerSettings.NEW_PLAYERS_FILE), FileAccess.WRITE)
	change.store_string(JSON.stringify({"SLAYER": "Sword9", "mojo": ""}))
	change.close()
	var changed_roster = ServerSettings.new()
	changed_roster.load_from(players_dir)
	check(changed_roster.player_hash("slayer") == ServerAuth.player_hash_of(changed_roster.players_salt, "slayer", "Sword9") and not changed_roster.players.has("mojo"), "a new password replaces the old one, and \"\" removes a player")
	check(((changed_roster.players["slayer"] as Dictionary)["keys"] as Array).has("key-one-aaaa"), "a changed password keeps the player's characters")
	var bad_name: FileAccess = FileAccess.open(players_dir.path_join(ServerSettings.NEW_PLAYERS_FILE), FileAccess.WRITE)
	bad_name.store_string(JSON.stringify({"two words": "x"}))
	bad_name.close()
	var refused_roster = ServerSettings.new()
	refused_roster.load_from(players_dir)
	check(refused_roster.problem != "", "a name with a space stops the server with the reason")
	DirAccess.remove_absolute(players_dir.path_join(ServerSettings.NEW_PLAYERS_FILE))
	DirAccess.remove_absolute(players_dir.path_join("server.json"))
	DirAccess.remove_absolute(players_dir)

	var link = BlockLinkServer.new()
	link.is_peer = func(_peer: int) -> bool: return false
	link.on_request = func(_peer: int, _keys: PackedInt32Array, _urgent: int) -> void: pass
	port += 1
	check(link.start(port) == port, "the block line listens")
	link.set_status({"name": "Hannibal's House", "players": 2, "max_players": 32, "locked": true})
	var tcp: StreamPeerTCP = StreamPeerTCP.new()
	tcp.connect_to_host("127.0.0.1", port)
	var reply: PackedByteArray = PackedByteArray()
	var asked: bool = false

	for i in 300:
		tcp.poll()

		if tcp.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			if not asked:
				var frame: PackedByteArray = PackedByteArray()
				frame.resize(8)
				frame.encode_u32(0, 4)
				frame.encode_u32(4, BlockLinkServer.KIND_STATUS)
				tcp.put_data(frame)
				asked = true

			if tcp.get_available_bytes() > 0:
				reply.append_array(tcp.get_data(tcp.get_available_bytes())[1])

		if reply.size() >= 8 and reply.size() >= 4 + int(reply.decode_u32(0)):
			break

		await process_frame

	var status: Variant = JSON.parse_string(reply.slice(8).get_string_from_utf8()) if reply.size() > 8 else null
	check(reply.size() > 8 and reply.decode_u32(4) == BlockLinkServer.KIND_STATUS, "a STATUS ask gets a status frame back")
	check(status is Dictionary and str(status.get("name")) == "Hannibal's House" and int(status.get("players")) == 2 and bool(status.get("locked")), "the status names the server, its players and its padlock")
	tcp.disconnect_from_host()
	link.stop()

	print("server auth: %d failures" % failures)
	quit(1 if failures > 0 else 0)
