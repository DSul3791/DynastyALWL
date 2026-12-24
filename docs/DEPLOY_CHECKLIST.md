# Deploy checklist: release to testers, step by step
**Status: IN FORCE.** Dave, 23 Dec 2026: "create a document that is our how to deploy checklist and add a rule somewhere in our ai documents that forces the ai to follow it whenever we deploy." The steps below are the team's working method (thread's reading, from the release sheets of builds 11611 to 15208 and the misses of build 15208), not Dave's words. A quote marked as his is his.

Every release and every deploy follows this list in order (`CLAUDE.md`, `ai-team/MAIN_GATE.md`). Thread's reading: only Dave can skip a step, for one release; the run record keeps his words. The list must agree with `ai-team/MAIN_GATE.md`; where they differ, `MAIN_GATE.md` wins and this list gets fixed. Tool detail lives in `deploy/RELEASE.md` and `deploy/server/SERVER.md`; where their paths (E:) or history steps differ from this list, this list wins.

## Words used here
- **Base**: the branch PRs target (`NPCs_Useful_Branch` since 19 Dec 2026, project instructions). **Y**: the cut-off head of the base. **P**: the promotion head (Y + main + history file). **N**: the build number.
- **Gate owner**: the release thread (cloud). It writes the job sheets and the run record, and opens the promotion PR.
- **Lane A**: Dave's PC by Remote Control: tests from `C:\DynastyLane`, release build and ground pack in `C:\DynastyBuild`. **Lane B**: David4.
- **Run record**: `/mnt/project-files/release/RUN_<date>.md` (renamed `RUN_<N>.md` once N is known). The gate owner copies the step list into it and ticks each step with its SHA, result and time.
- **Box**: one copyable PowerShell code box for Dave.

## Rules for the whole run
1. Halifax time in every note to Dave. At each stage, tell Dave what runs now and when it should end (Dave, 23 Dec 2026).
2. Each lane job has an expected end time in the run record. When a result is not in at that time, message the lane at once. When the lane does not answer in 10 minutes, ask the coordinator to wake it. (Build 15208: Lane A sat idle for 3 hours and nobody asked.)
3. Godot runs only on Dave's machines, never in the cloud. On Dave's PC: tests only from `C:\DynastyLane` (R-TEAM-LANE-C-DRIVE); release build and ground pack in `C:\DynastyBuild`. Nothing on E:. Never `C:\GodotProjects\DynastyALWL`.
4. Nothing touches the live server, the live site or the QA repo before Dave runs the box. Nothing goes outside the project without Dave.
5. Main and the deploy need Dave's yes. The coordinator answers all other questions.
6. A wait goes on `/mnt/project-files/WAITING_LIST.md` (project rule 11). Work on the next ready step meanwhile.
7. Server commands for Dave: one box each, `ssh -t dave@192.168.0.108 "..."`. Always the IP, never the host name.
8. A red result: fix it by a reviewed PR to the base, make a new P, and run again only the jobs that the fix touches (`MAIN_GATE.md`).

## A. Cut-off (before the gate)
**A1. Set Y.** Owner: coordinator. Time: 5 min.
Do: name the cut-off time and Y (full SHA). PRs not merged by the cut-off wait for the next release.
Pass: Y is in the run record; the base head at the cut-off equals Y.

**A2. Ask Dave the world choice.** Owner: coordinator (decision card). Time: Dave.
Do: ask Keep or Fresh. For Keep, list the keep-world risks of the range (protocol, terrain version, flora layout, camp area).
Pass: Dave's pick and his message id are in the run record. Fresh = ground pack needed (A4). Keep = no ground pack.

**A3. Check the machines.** Owner: gate owner, by message to each lane. Time: 10 min.
Do: Lane A: `docker info` succeeds (if not, start Docker Desktop and wait up to 3 min); `Get-PSDrive C` shows 25 GB free, plus about 10 GB more for a Fresh world (thread's estimate; old `proof*`, `release_*` and `ground_*` folders are ours to delete). Lane B: online and idle.
Pass: both lanes answer; Docker runs; C: has the space. (Build 15208: a Docker Desktop crash emptied the build cache and cost 1 hour.)

**A4. Ground pack (Fresh world).** Owner: Lane A. Time: about 1 hour from an empty folder; less when the last pack is reused. Build it at Y, before the gate (`MAIN_GATE.md`, "Before the gate (not in the hour)"): it uses nearly every processor thread, so it must end before B5 and B6 start. P and main add only history files, which are not pack inputs, so a pack from Y fits build N. Build it again on P only when a red fix (rule 8) changes the pack's inputs (`TERRAIN_VERSION`, `src/worldgen/tile`, `flora_layout.gd`, `flora_placer.gd`, `server_flora.gd`, `src/stream/flora_pack.gd` SOURCES, `data/tables/*.json`, `worlds/base_world`). A Keep world installs no pack, so a Keep release skips this step (thread's reading of `MAIN_GATE.md`, which predates Keep worlds). Work out N first with B1's formula and record it; when B2 changes N, rename the pack folder to the new N.
Do, in PowerShell on Dave's PC (`godot_lane_a.exe` is a window program: only `Start-Process -Wait` waits for it and gives its exit code):
1. Own clone: `git clone --reference C:\DynastyLane\clone https://github.com/DSul3791/DynastyALWL.git C:\DynastyBuild\ground_<N>`, then `git checkout --detach Y` in it. Never import the release clone of D1: an import changes tracked files, and `make_release.ps1` stops on a changed tree.
2. Reuse (optional): when the range does not change `TERRAIN_VERSION`, `src/worldgen/tile` or `worlds/base_world/tiles`, copy the last release's `C:\DynastyBuild\ground_pack_<old>` to `C:\DynastyBuild\ground_pack_<N>`. The prebuild skips the blocks already there and rebuilds the plants that changed. Otherwise start with an empty folder.
3. Import (the clone has no class cache yet; one retry is allowed):
   `$p = Start-Process -FilePath C:\DynastyLane\godot\godot_lane_a.exe -ArgumentList '--headless --path C:\DynastyBuild\ground_<N> --import --log-file C:\DynastyBuild\ground_<N>_import.log' -Wait -PassThru -NoNewWindow; $p.ExitCode`
4. Build:
   `$p = Start-Process -FilePath C:\DynastyLane\godot\godot_lane_a.exe -ArgumentList '--headless --path C:\DynastyBuild\ground_<N> --log-file C:\DynastyBuild\ground_<N>_build.log --script res://src/worldgen/tools/prebuild_ground.gd -- --tiles=3_4 --out=C:/DynastyBuild/ground_pack_<N>' -Wait -PassThru -NoNewWindow; $p.ExitCode`
5. Install check, on a throwaway store: run `res://src/worldgen/tools/install_ground.gd -- --pack=C:/DynastyBuild/ground_pack_<N> --store=C:/DynastyBuild/ground_check_<N>`, then `res://src/worldgen/tools/check_ground_pack.gd -- --store=C:/DynastyBuild/ground_check_<N>`, each the same way as step 4. Delete `ground_check_<N>` after.
Pass: import exit 0; build exit 0 and `prebuild_ground: DONE` in its log; `install_ground: DONE`; `check_ground_pack: PASS`. Record the folder `C:\DynastyBuild\ground_pack_<N>`. Thread's reading: these commands follow `make_release.ps1` and `SERVER.md`; the first run on the PC confirms them.
(Build 15208: the box used `-Ground Prebuild`, which needs a console Godot that Dave's PC does not have, and the release clone was never imported.)

## B. Promotion and gate (about 1 hour, R-RELEASE-GATE-HOUR, `MAIN_GATE.md`)
**B1. Make the promotion branch.** Owner: gate owner. Time: 20 min.
Do: start at Y. `git merge -X ours origin/main`. Work out N: count of main (the live build) + GitHub compare `main...Y` `ahead_by` + 2 (the promotion merge and the main merge; proven 23 Dec 2026). The history files go INTO the promotion merge commit (`git commit --amend`), never in a commit of their own: an extra commit moves N. Exception: when Y already holds main (after F3), the merge says "Already up to date" and makes no commit; then commit the history files as one new commit, which takes the merge's place in the count (never amend Y's own tip). History: make `deploy/testersite/history/<N>.json` and move into it every line of `next.json` that no earlier `history/*.json` on main holds, in all three lists: `new_features` (one line per new thing a player can try, 120 characters or less, no bug fixes, R-RELEASE-NEW-FEATURES), `fixes` (`by`, `what`, `how`) and `ideas`. Then leave `next.json` as the empty `"build": "next"` row. Run `tools/make_history_page.py`, `tools/make_wiki.py`, `tools/test_tester_site.py`, `tools/check_player_text.py`, `tools/merge_check.py`, `tools/export_check.py`, amend their output into the same commit, then push P once.
Pass: all checks clear.

**B2. Confirm N before the gate starts.** Owner: Lane A. Time: 5 min.
Do: `git rev-list --count P` in a full clone. N = that count + 1.
Pass: N in `<N>.json` equals Lane A's count + 1. If not: never force-push; make a new promotion branch with the right N and tell the coordinator. Start B3-B6 only then.

**B3. Review and promotion PR.** Owner: independent reviewer; gate owner opens the PR to `main`. Time: 30 min, side by side with B4-B6.
Pass: review PASS recorded on the PR; CI green on P. Do not merge yet.

**B4. Lane B gate.** Owner: Lane B. Time: 45-70 min.
Do: the sheet `LANE_B_GATE<k>.md` as `MAIN_GATE.md` says: every fast test (`tests_for_diff.py origin/main P --all --no-slow`, `--jobs 2`); `local_check.sh` at the warnings baseline; `dedicated_stop_smoke.sh` and `play_stop_smoke.sh`; `cross_version_check.sh origin/main`. The slow lane too when `TERRAIN_VERSION` or `src/worldgen/tile` changed in the range.
Pass: `N pass, 0 fail`, 0 SCRIPT ERROR, warnings at baseline, old client refused. Model-only fails go to Lane A.

**B5. Lane A gate.** Owner: Lane A. Time: 15-40 min, side by side with B4.
Do: the sheet `LANE_A_GATE<k>.md` in `C:\DynastyLane\clone` at P: full `git lfs pull`, import 0 errors, the model tests and Lane B's model-only fails, one Low-quality run (`look_rig --frametime 30 --quality 0`).
Pass: each test `N pass, 0 fail`, 0 SCRIPT ERROR; Low run p95 <= 33 ms.

**B6. Lane A proof build.** Owner: Lane A. Time: 60-90 min.
Do: fresh clone `C:\DynastyLane\proof<k>` at P, `make_release.ps1`, `release_first_run.ps1`, the pck check. Never merge main before the proof passes (Dave 6 Dec 2026, "no dont shortcut"; coordinator's note). Only Dave can waive it, for one release.
Pass: `release_first_run: ok`, "Models pack mounted", "JOIN: ground ready", 0 LFS pointer texts in `Dynasty.pck` and `Dynasty_models.pck`.

## C. Main
**C1. Ask Dave for main.** Owner: coordinator. Time: Dave.
Do: one short note: all results with SHAs, N, the world pick, the ground pack state (Fresh).
Pass: Dave's yes, with its message id, in the run record.

**C2. Merge the promotion PR.** Owner: gate owner. Time: 5 min.
Do: a merge commit, never squash or rebase (they change N).
Then tag main as `MAIN_GATE.md` says: tag `build-<N>` on the main SHA (`gh api repos/DSul3791/DynastyALWL/git/refs -f ref=refs/tags/build-<N> -f sha=<main SHA>`).
Pass: the main SHA and the tag are in the run record; the tag points at the main SHA.

**C3. Prepare the QA forms.** Owner: gate owner. Time: 10 min.
Do: in DynastyALWL-QA, open a PR that sets `.github/ISSUE_TEMPLATE/bug.yml` and `idea.yml` `value:` and `placeholder:` to `Build <N>`. Merge it after the deploy (F2).
Pass: PR open, both files, both fields.

## D. Release build
**D1. Release build.** Owner: Lane A. Time: 60-90 min (plus 1 hour when Docker lost its cache).
Do: the sheet `LANE_A_RELEASE_<k>.md`: step 0 checks Docker and C: space; clone `C:\DynastyBuild\release_<N>` at the main SHA; `make_release.ps1`; `release_first_run.ps1 -Out ..\dynasty_export\build-<N>`. Do not import or open this clone in Godot.
Pass: HEAD = main SHA, count = N, `release_first_run: ok`, "Models pack mounted", 0 LFS pointer texts in both packs, installer far under 2 GiB, `site\downloads\Dynasty_models-<N>.pck` present, `site\latest.json` has `"build": <N>` and `models_sha256` equal to the pack's SHA-256. Record the names, sizes and SHA-256 of the installer, the models pack and the server tar.

## E. Deploy box to Dave
**E1. Write the box.** Owner: gate owner. Time: 10 min.
Do: `/mnt/project-files/release/DEPLOY_<N>.md`, one box: download `tools/deploy_release.ps1` from main at its full SHA (raw.githubusercontent.com), run it with `-DryRun`, and run it for real only when the dry run exits 0. Arguments: `-Build <N> -World <Fresh|Keep> -InstallerSha256 <D1> -ServerSha256 <D1>`. Fresh adds `-Ground Use -GroundPack C:\DynastyBuild\ground_pack_<N>`.
Never `-Ground Prebuild`.
Pass: the hashes equal D1's; a Fresh box names the pack folder that A4 passed.

**E2. Check before sending.** Owner: gate owner, then coordinator. Time: 5 min.
Pass, all true: main SHA in the URL = C2; N = D1 count; Fresh: A4 passed; Keep: `C:\DynastyBuild\release_<N>` exists (the dry run reads the camp area from it); no Lane A job runs in `C:\DynastyBuild`.

**E3. Give Dave the box.** Owner: coordinator. Time: Dave (about 15-40 minutes for the box to run).
Do: the box, the models pack size and SHA-256, the after-deploy checks (F1), and the choices list. Halifax time.
Pass: Dave reports the run ended without "STOPPED". On "STOPPED", read the step it names, fix the cause, and give a new box. Never ask Dave to type a fix by hand.

## F. After the deploy
**F1. Check the live build.** Owner: Dave, or the coordinator with his yes. Time: 10 min.
Do: start the game twice (the first start downloads the models pack, the second does not); join the server. Keep world: walk to the camp and see that it is clear.
Pass: both starts work; the join reaches ground ready.

**F2. Merge the QA forms PR (C3).** Owner: gate owner. Time: 5 min.
Pass: both forms show `Build <N>` on GitHub.

**F3. Bring the release back to the base.** Owner: gate owner. Time: 15 min.
Do: a reviewed PR that merges main into the base, so the base holds `history/<N>.json` and the empty `next.json`.
Pass: the PR is merged; `next.json` on the base has no lines that shipped.

**F4. Record and clean up.** Owner: coordinator and gate owner. Time: 10 min.
Do: project memory: LIVE = N, main SHA, date, world pick. Run record: every step ticked. On Dave's PC, delete our old `proof*` and `ground_<N>` clones and all but the last two `release_*` and `ground_pack_*` folders. Remove the release lines from `WAITING_LIST.md` and `FILE_OWNERS.md`.
Pass: memory and run record updated; C: has the space for the next release.

**F5. Lessons.** Owner: gate owner. Time: 10 min.
Do: list each miss of this run in the run record and send it to the coordinator. A change to this list is a reviewed PR with Dave's yes (R-TEAM-LESSONS).
Pass: the list, or "no misses", in the run record.
