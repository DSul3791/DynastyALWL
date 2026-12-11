extends SceneTree

# The game's auto-update page (scenes/update/update.gd): which latest.json makes it update, the site address, the installer's arguments
# and the history list for the window after an update.
# The download, unzip and install run only on a stamped Windows build (a release check on Dave's PC covers them).
#   godot --headless --path . --script res://src/worldgen/tools/test_self_update.gd

const UpdatePage := preload("res://scenes/update/update.gd")
const SHA := "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

var failures: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)

	if not ok:
		failures += 1


func _initialize() -> void:
	check(UpdatePage.site_url("hannibalshouse.duckdns.org:24600") == "https://hannibalshouse.duckdns.org", "the site is the official server's host over https")
	check(UpdatePage.site_url("") == "", "no official server: no site")
	var row: String = JSON.stringify({"build": 13000, "zip": "/downloads/Dynasty-build-13000.zip", "size_mb": 900, "sha256": SHA.to_upper(), "date": "x"})
	var got: Dictionary = UpdatePage.newer(row, 12900)
	check(int(got.get("build", 0)) == 13000 and got.get("zip") == "/downloads/Dynasty-build-13000.zip" and got.get("sha256") == SHA, "a newer build is taken, hash in lower case")
	check(UpdatePage.newer(row, 13000).is_empty(), "the same build: no update")
	check(UpdatePage.newer(row, 13100).is_empty(), "an older build on the site: no update")
	check(UpdatePage.newer(row, 0).is_empty(), "an unstamped (editor) build never updates")
	check(UpdatePage.newer("not json", 12900).is_empty(), "a broken latest.json: no update")
	check(UpdatePage.newer(JSON.stringify({"build": 13000, "zip": "/downloads/x.zip"}), 12900).is_empty(), "no hash: no update")
	check(UpdatePage.newer(JSON.stringify({"build": 13000, "zip": "/../x.zip", "sha256": SHA}), 12900).is_empty(), "a zip path with .. is refused")
	check(UpdatePage.newer(JSON.stringify({"build": 13000, "zip": "/downloads/x.exe", "sha256": SHA}), 12900).is_empty(), "only a zip is taken")
	var args: PackedStringArray = UpdatePage.installer_args("C:/Games/Dynasty")
	check(args.has("/VERYSILENT") and args.has("/DIR=C:\\Games\\Dynasty") and args.has("/relaunch=1"), "silent install into the game's own folder, then a restart")
	var history: String = FileAccess.get_file_as_string("res://deploy/testersite/site/history.json")
	var builds: Array = UpdatePage.history_builds(history)
	check(builds.size() > 0 and (builds[0] as Dictionary).has("fixes"), "the site's history.json gives the builds for the after-update window")
	check(str((builds[0]["fixes"][0] as Dictionary).get("by", "")) != "", "each row names who reported it (column 1)")
	check(UpdatePage.history_builds("[]").is_empty() and UpdatePage.history_builds("{\"builds\": 3}").is_empty(), "a broken history.json shows no window")
	check(not UpdatePage.should_check(), "an unstamped headless run never checks")
	print("test_self_update: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
