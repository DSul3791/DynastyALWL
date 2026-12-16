extends SceneTree

# The game's auto-update page (scenes/update/update.gd): which latest.json makes it update, the site address, the installer's arguments
# and the history list for the window after an update; Esc > Settings > Features list / Bug Fixes use the same window on the game's own copy
# (data/update_history.json, R-RELEASE-NEW-FEATURES).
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
	# The models pack beside the game (Dave 15 Dec 2026): only for my own build, a .pck under the site, with its hash.
	var models: Dictionary = UpdatePage.models_pack(JSON.stringify({"build": 13000, "models": "/downloads/Dynasty_models-13000.pck", "models_sha256": SHA.to_upper()}), 13000)
	check(models.get("pck") == "/downloads/Dynasty_models-13000.pck" and models.get("sha256") == SHA, "my build's models pack is taken, hash in lower case")
	check(UpdatePage.models_pack(JSON.stringify({"build": 13001, "models": "/downloads/m.pck", "models_sha256": SHA}), 13000).is_empty(), "another build's models pack: none (the installer update comes first)")
	check(UpdatePage.models_pack(JSON.stringify({"build": 13000, "zip": "/downloads/x.zip", "sha256": SHA}), 13000).is_empty(), "an older latest.json with no models: none")
	check(UpdatePage.models_pack(JSON.stringify({"build": 13000, "models": "/../m.pck", "models_sha256": SHA}), 13000).is_empty(), "a models path with .. is refused")
	check(UpdatePage.models_pack(JSON.stringify({"build": 13000, "models": "/downloads/m.pck", "models_sha256": "abc"}), 13000).is_empty(), "a bad models hash: none")
	check(not UpdatePage.mount_models(), "an editor run mounts no models pack (res:// has the models)")
	var args: PackedStringArray = UpdatePage.installer_args("C:/Games/Dynasty")
	check(args.has("/SILENT") and not args.has("/VERYSILENT") and args.has("/DIR=C:\\Games\\Dynasty") and args.has("/relaunch=1"), "silent install with its progress shown (QA #154) into the game's own folder, then a restart")
	var history: String = FileAccess.get_file_as_string("res://deploy/testersite/site/history.json")
	var builds: Array = UpdatePage.history_builds(history)
	check(builds.size() > 0 and (builds[0] as Dictionary).has("fixes"), "the site's history.json gives the builds for the after-update window")
	check(str((builds[0]["fixes"][0] as Dictionary).get("by", "")) != "", "each row names who reported it (column 1)")
	check(UpdatePage.history_builds("[]").is_empty() and UpdatePage.history_builds("{\"builds\": 3}").is_empty(), "a broken history.json shows no window")
	check(not UpdatePage.should_check(), "an unstamped headless run never checks")
	# The game's own copy has every build, "next" too, and the Settings windows split it: features + ideas, or fixes.
	var game: Array = UpdatePage.history_builds(FileAccess.get_file_as_string("res://data/update_history.json"))
	check(game.size() == builds.size() + 1 and str(game[0].get("build")) == "next", "data/update_history.json holds every build, the next one first")
	var holder := Control.new()
	root.add_child(holder)
	var rows: Array = [{"build": 13000, "date": "d", "new_features": ["Try the river net."], "fixes": [{"by": "Ann", "what": "W", "how": "H"}], "ideas": [{"by": "Bo", "what": "I", "how": "J"}]}]
	var feat_text: String = _texts(UpdatePage.history_window(holder, rows, "F", UpdatePage.FEATURE_PARTS))
	var fix_text: String = _texts(UpdatePage.history_window(holder, rows, "B", UpdatePage.FIX_PARTS))
	check(feat_text.contains("Try the river net.") and feat_text.contains("Bo") and not feat_text.contains("Ann"), "Features list: new features and ideas, no fixes")
	check(fix_text.contains("Ann") and fix_text.contains("W - Fix: H") and not fix_text.contains("river net"), "Bug Fixes: fixes only, the reporter in column 1")
	check(UpdatePage.history_builds(JSON.stringify({"builds": [{"build": 1, "new_features": ["x"]}]})).size() == 1, "a build with only new features is listed")
	print("test_self_update: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)


# Every label's text in the window that `close` closes.
func _texts(close: Button) -> String:
	var out: String = ""

	for label: Node in (close.get_meta("window") as Node).find_children("*", "Label", true, false):
		out += (label as Label).text + "\n"

	return out
