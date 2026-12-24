# Deploy checklist: release to testers, step by step
**Status: IN FORCE. Dave, 23 Dec 2026: "create a document that is our how to deploy checklist and add a rule somewhere in our ai documents that forces the ai to follow it whenever we deploy."**

Every release and every deploy follows this list in order (`CLAUDE.md`, `ai-team/MAIN_GATE.md`). Do not skip a step. Only Dave can skip a step, for one release; write his words in the run record. The detail of each tool lives in `ai-team/MAIN_GATE.md`, `deploy/RELEASE.md` and `deploy/server/SERVER.md`; this list gives the order, the owner, the usual time and the pass check.

Written from the weekly releases 1-23 Dec 2026 (builds 11611 to 15208) and the misses of build 15208.

## Words used here
- **Base**: `NPCs_Useful_Branch` (the working branch). **Y**: the cut-off head of the base. **P**: the promotion head (Y + main + history file). **N**: the build number.
- **Gate owner**: the release thread (cloud). It writes the job sheets and the run record, and opens the promotion PR.
- **Lane A**: Dave's PC by Remote Control, from `C:\DynastyLane` (tests) and `C:\DynastyBuild` (release build, ground pack). **Lane B**: David4.
- **Run record**: `/mnt/project-files/release/RUN_<N>.md`. The gate owner copies the step list into it and ticks each step with its SHA, result and time.
- **Box**: one copyable PowerShell code box for Dave.

## Rules for the whole run
1. Halifax time in every note to Dave. At each stage, tell Dave what runs now and when it should end (Dave 23 Dec 2026).
2. Expected end time for every lane job, in the run record. When a result is not in at its expected end, message the lane at once. When the lane does not answer in 10 minutes, ask the coordinator to wake it. (Build 15208: Lane A sat idle for 3 hours and nobody asked.)
3. Godot runs only on Dave's machines: tests from `C:\DynastyLane` (R-TEAM-LANE-C-DRIVE); release build and ground pack in `C:\DynastyBuild`. Nothing on E:. Never `C:\GodotProjects\DynastyALWL`. No Godot in the cloud.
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
Pass: Dave's pick and his message id are in the run record. Fresh = ground pack needed (D2). Keep = no ground pack.

**A3. Check the machines.** Owner: gate owner, by message to each lane. Time: 10 min.
Do: Lane A: `docker info` succeeds (if not, start Docker Desktop and wait up to 3 min); `Get-PSDrive C` shows 25 GB free or more (old `proof*` and `release_*` folders are ours to delete). Lane B: online and idle.
Pass: both lanes answer; Docker runs; C: has 25 GB. (Build 15208: a Docker Desktop crash emptied the build cache and cost 1 hour.)

## B. Promotion and gate (about 1 hour, R-RELEASE-GATE-HOUR)
**B1. Make the promotion branch.** Owner: gate owner. Time: 20 min.
Do: start at Y. `git merge -X ours origin/main`. Keep `deploy/testersite/history/next.json` as the empty `"build": "next"` row. Add `deploy/testersite/history/<N>.json`: one line per new player feature, 120 characters or less, no bug fixes (R-RELEASE-NEW-FEATURES). Run `make_history_page.py`, the wiki and tester-site checks, `check_player_text`, `merge_check.py`, `export_check.py`.
Pass: all checks clear. Any later change is an amend: an extra commit moves N.

**B2. Get N.** Owner: Lane A. Time: in B4.
Do: report `git rev-list --count P` from a full clone. N = that count + 1 (the main merge commit). The cloud clone is shallow; its count is not valid.
Pass: N in `<N>.json` equals Lane A's count + 1.

**B3. Review and promotion PR.** Owner: independent reviewer; gate owner opens the PR to `main`. Time: 30 min, side by side with B4-B6.
Pass: review PASS recorded on the PR; CI green on P. Do not merge yet.

**B4. Lane B gate.** Owner: Lane B. Time: 45-70 min.
Do: the gate sheet `LANE_B_GATE<k>.md` (fast tests of the range, `local_check.sh` at the warnings baseline, stop smokes, `cross_version_check.sh origin/main`).
Pass: `N pass, 0 fail`, 0 SCRIPT ERROR, warnings at baseline, old client refused.

**B5. Lane A model tests.** Owner: Lane A. Time: 15-40 min, side by side with B4.
Do: the sheet `LANE_A_GATE<k>.md` in `C:\DynastyLane\clone` at P, full `git lfs pull`, import 0 errors.
Pass: each test `N pass, 0 fail`, 0 SCRIPT ERROR.

**B6. Lane A proof build.** Owner: Lane A. Time: 60-90 min.
Do: fresh clone `C:\DynastyLane\proof<k>` at P, `make_release.ps1`, `release_first_run.ps1`. Never merge main before the proof passes (Dave 6 Dec 2026, "no dont shortcut"). Only Dave can waive it, for one release.
Pass: `release_first_run: ok`, "Models pack mounted", "JOIN: ground ready".

## C. Main
**C1. Ask Dave for main.** Owner: coordinator. Time: Dave.
Do: one short note: all results with SHAs, N, the world pick.
Pass: Dave's yes, with its message id, in the run record.

**C2. Merge the promotion PR.** Owner: gate owner. Time: 5 min.
Pass: main SHA recorded; `git rev-list --count <main SHA>` = N (Lane A checks it in D1).

**C3. Prepare the QA forms.** Owner: gate owner. Time: 10 min.
Do: in DynastyALWL-QA, open a PR that sets `.github/ISSUE_TEMPLATE/bug.yml` and `idea.yml` `value:` and `placeholder:` to `Build <N>`. Merge it after the deploy (F2).
Pass: PR open, both files, both fields.

## D. Release build and ground pack
**D1. Release build.** Owner: Lane A. Time: 60-90 min (plus 1 hour when Docker lost its cache).
Do: the sheet `LANE_A_RELEASE_<k>.md`: step 0 checks Docker and C: space; clone `C:\DynastyBuild\release_<N>` at the main SHA; `make_release.ps1`; `release_first_run.ps1 -Out ..\dynasty_export\build-<N>`.
Pass: HEAD = main SHA, count = N, `release_first_run: ok`, "Models pack mounted", 0 LFS pointer texts in both packs, installer far under 2 GiB, `site\downloads\Dynasty_models-<N>.pck` present, `site\latest.json` has `"build": <N>` and `models_sha256` equal to the pack's SHA-256. Record the names, sizes and SHA-256 of the installer, the models pack and the server tar.

**D2. Ground pack (Fresh world only).** Owner: Lane A. Time: about 1 hour from nothing; about 25 minutes when only plants changed. Start it as soon as D1's clone exists; run it side by side with D1 or right after it, never after the box.
Do, in `C:\DynastyBuild`:
1. Import the release clone (it has no class cache yet): `C:\DynastyLane\godot\godot_lane_a.exe --headless --path C:\DynastyBuild\release_<N> --import`
2. Build the pack: `C:\DynastyLane\godot\godot_lane_a.exe --headless --path C:\DynastyBuild\release_<N> --script res://src/worldgen/tools/prebuild_ground.gd -- --tiles=3_4 --out=C:/DynastyBuild/ground_pack_<N>`
Pass: the import ends with exit 0; the build ends `prebuild_ground: DONE`. Record the folder `C:\DynastyBuild\ground_pack_<N>`.
(Build 15208: the box used `-Ground Prebuild`, which needs a console Godot that Dave's PC does not have, and the release clone was never imported.)

## E. Deploy box to Dave
**E1. Write the box.** Owner: gate owner. Time: 10 min.
Do: `/mnt/project-files/release/DEPLOY_<N>.md`, one box: download `tools/deploy_release.ps1` from main at its full SHA (raw.githubusercontent.com), run it with `-DryRun`, and run it for real only when the dry run exits 0. Arguments: `-Build <N> -World <Fresh|Keep> -InstallerSha256 <D1> -ServerSha256 <D1>`. Fresh adds `-Ground Use -GroundPack C:\DynastyBuild\ground_pack_<N>`.
Never `-Ground Prebuild`.
Pass: the hashes equal D1's; a Fresh box names a pack folder that D2 finished.

**E2. Check before sending.** Owner: gate owner, then coordinator. Time: 5 min.
Pass, all true: main SHA in the URL = C2; N = D1 count; Fresh: D2 says DONE; Keep: `C:\DynastyBuild\release_<N>` exists (the dry run reads the camp area from it); no Lane A job runs in `C:\DynastyBuild`.

**E3. Give Dave the box.** Owner: coordinator. Time: Dave (about 15-40 minutes for the box to run).
Do: the box, the models pack size and SHA-256, the after-deploy checks (F1), and the choices list. Halifax time.
Pass: Dave reports the run ended without "STOPPED". On "STOPPED", read the step it names, fix the cause, and give a new box. Never ask Dave to type a fix by hand.

## F. After the deploy
**F1. Check the live build.** Owner: Dave, or the coordinator with his yes. Time: 10 min.
Do: start the game twice (the first start downloads the models pack, the second does not); join the server. Keep world: walk to the camp and see that it is clear.
Pass: both starts work, the join reaches ground ready.

**F2. Merge the QA forms PR (C3).** Owner: gate owner. Time: 5 min.
Pass: both forms show `Build <N>` on GitHub.

**F3. Bring the release back to the base.** Owner: gate owner. Time: 15 min.
Do: a reviewed PR that merges main into the base, so the base holds `history/<N>.json` and the empty `next.json`.
Pass: the PR is merged; `next.json` on the base has no lines that shipped.

**F4. Record and clean up.** Owner: coordinator and gate owner. Time: 10 min.
Do: project memory: LIVE = N, main SHA, date, world pick. Run record: every step ticked. Delete old `proof*` folders and all but the last two `release_*` and `ground_pack_*` folders on Dave's PC (ours only). Remove the release lines from `WAITING_LIST.md` and `FILE_OWNERS.md`.
Pass: memory and run record updated; C: has 25 GB free for the next release.

**F5. Lessons.** Owner: gate owner. Time: 10 min.
Do: each miss of this run becomes a change to this list, in a reviewed PR (WORKFLOW.md "Lessons loop").
Pass: the PR link, or "no misses", in the run record.
