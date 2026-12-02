# main promotion gate
**Status: IN FORCE. Moved unchanged from `TEST_GATES.md` (27 Nov 2026); read only at a `main` promotion. Its limits change only with Dave's approval.** The dev rules (`TEST_GATES.md`) still apply to every PR in the candidate.

All required CI on exact proposed merge SHA green; required suite including correct voxel build and environment-specific tests completed; independent human/AI non-author review recorded; game launch/world load and affected visuals/interaction verified on PC; no known severe regressions; material contract/architecture changes are specifically approved; actual GitHub branch rules require checks/reviews. After merge verify new main exact SHA and tag. If GitHub 'merge queue' changes commit SHA, rerun/verify checks for the actual candidate per branch settings.

### Main gate jobs (slimmed 22 Nov 2026; from the gate after the Z2 run)
Each check runs once, on the machine it needs. Fresh import on both machines (their other jobs need it).
- **Lane B (Linux):** validators (`local_check.sh`: item validator, warnings, island table; look names run in the cloud `merge_check.py`); the slow lane (`--slow`, all four); terrain/starter-cache checks; server smokes (`dedicated_stop_smoke.sh` 2 runs, `play_stop_smoke.sh`, `join_password_smoke.sh`, the `--dedicated` admin check).
- **Lane A (Dave's PC, Windows):** the fast and timing tests (`tests_for_diff.py origin/main <Y> --all --no-slow`: Lane B runs the slow lane); local Play and the join/build-refusal smokes; the window session.
- **Pictures:** only looks whose files changed since their last Lane A picture. A picture taken at a PR head counts at the gate when its look files are byte-identical at the candidate; the gate record lists the carried-over pictures and their source SHA.
- **Frame time:** the 3 cold runs at the spawn stay deciding, with the written limits. The hair Low-quality check runs only when hair or avatar files changed since main; the rig frame time (record only) is not a gate job.
- **A red needing a fix:** the fix is reviewed as usual, then only the jobs whose inputs the fix touches run again at the new SHA: its `--wide` plan (not `--all`), pictures for its picture paths, frame time if it changes `src/` or `scenes/` runtime code, the server smokes if it changes `src/stream`, `src/server`, `scenes/terrain_server` or join code, the import if it changes `project.godot`, `addons/` or assets. A docs-only fix reruns nothing. Every other job's result carries over, recorded with its SHA. Two fixes in one gate, or a fix in shared base files (`project.godot`, a hub), rerun the whole gate.
Provenance: Dave, 22 Nov 2026 16:03-16:04 UTC, project chat: "a full audit of our testing process [...] how to make it the slimmest, fastest, lightest weight, Testing that can be while still protecting us from broken code"; "There’s no point in giving me a list just show me the results". Before this, the validators ran on both machines (A2 and B2), `test_worldgen` and `test_bake_from_record` ran on both machines, and any fix reran every job.

### Slim gate (Dave, 2 Dec 2026: R-RELEASE-SLIM-GATE)
For a promotion whose changes since the last fully passed gate are small (no protocol, terrain-version or save-format change, no change to `project.godot` or a hub), the coordinator may run the slim gate instead of the full jobs. Range = last green gate head..candidate.
- **Cloud:** `merge_check.py`, `export_check.py`, one independent review of the range.
- **Lane B:** `tests_for_diff.py <last gate head> <Y> --wide` (tests that need models go to Lane A), `local_check.sh` (warnings at baseline), `dedicated_stop_smoke.sh` once, `play_stop_smoke.sh`.
- **Lane A:** the tests from that plan that need models, the packaged build (`make_release.ps1`, `release_first_run.ps1`) and a pck check for the range's new or changed models (no LFS pointer texts).
- **Carried over:** pictures (looked at on each PR), the slow lane, starter cache, cross-version, frame time and hair Low, unless the range touches their inputs.
First used for build 11689 (gate record on #2118).
