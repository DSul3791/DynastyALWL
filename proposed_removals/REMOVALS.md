# Proposed removals (waiting for Dave's approval)
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| src/builder/ (36 .gd + .uid), scenes/builder/world_builder.* | Sonny, FINAL 793 merge (build 810) | 25 Oct | old world builder, unused since the tile pipeline | tools and src/worldgen |
| world_preview.tscn | Sonny, 793 | 25 Oct | preview scene of the old builder | none |
| worlds/base_world/base_stratigraphy.tres | Sonny, 793 | 25 Oct | resource of the old builder | tile data |
| tools/bake_island_queue.ps1, tools/island_queue.txt | Sonny, 793 | 25 Oct | old bake queue | tools/bake scripts of the tile pipeline |
| src/worldgen/tools/test_pond_outlet.gd | Sonny, 793 | 25 Oct | test of a removed pond rule | none |
Restored here by Tyler on 25 Oct 18:10 UTC from commit 804932bf (the tree just before the 793 merge) so nothing is lost; the live copies stay deleted in the tree until Dave says otherwise. Say "bring it back" on the card to restore any of them.

## Bloat clean-up, 29 Oct 2026 (Claude, branch claude/bloat-safe-removals; audit in NerdRunner/BLOAT_AUDIT_2026-10-29.md)
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| scenes/client/client_main.*, scenes/server/server_main.*, src/client/client_world.gd, local_baked_block_store.gd, local_baked_voxel_stream.gd, local_region_provider.gd, src/shared/network_bridge.gd, src/server/server_world_regions.gd | Claude | 29 Oct | old client/server pair, only reachable with --role=client / --role=server, which nothing starts (NET-001 lived here) | "play" role: terrain_server + terrain_client |
| src/shared/baked_region_format.gd, baked_region_reader.gd, baked_world_config.gd, baked_block_codec.gd, baked_voxel_layout.gd, baked_implicit_block_factory.gd, region_catalog.gd, region_manifest.gd, region_mapper.gd | Claude | 29 Oct | old region-file API, used only by the old client and by each other | tile files (src/worldgen/tile) |
| src/shared/geology_properties.gd | Claude | 29 Oct | used only by the old builder (already in this folder) | none |
| src/worldgen/tile/tile_erosion.gd | Claude | 29 Oct | old per-tile erosion, not run since the pre-carve; the baker only borrowed it to hold heights | erosion_delta_v2.bin pre-carve |
| src/worldgen/tools/sonny_wcheck, sketch_ray, pond_profile, water_window, river_ends, profile_join, island_profile, water_surface_check (.gd) | Claude | 29 Oct | one-off diagnostics, referenced by nothing | none |
| tools/gate.sh, gate_queue.sh, gate_nightly.sh | Claude | 29 Oct | David3 (Linux box) gates; that machine no longer runs this project | tools/gate_pc.sh |
| tools/ship_run.sh | Claude | 29 Oct | byte-identical copy of tools/ship.sh, used by nothing | tools/ship.sh |
| worlds/base_world/world_definition.tres, world_preview.png, world_preview_scour.png (+ .import) | Claude | 29 Oct | used only by the old builder | none |
| addons/water_core/bin/~libwatercore.windows.template_release.x86_64.dll | Claude | 29 Oct | leftover temp lock copy of the water DLL (never commit temp DLLs) | the real DLL beside it |
| src/client/crash_breadcrumb.gd.uid | Claude | 29 Oct | orphan: its script is gone | none |
Also removed inside live files (git history keeps them): 23 functions nothing called, about 25 constants nothing read, the never-run water-settle step in src/admin/tile_bake_launcher.gd, client scenery boulders (SCENERY_BOULDERS was false) in grass_view.gd, breathing sounds (BREATHING was false) in breath_sounds.gd, and the launcher roles client/server/builder.

## Finished tools, 29 Oct 2026 (Claude, branch claude/debloat)
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| src/worldgen/tools/analyze_land.gd, flora_map.gd, stitch_water_seams.gd, river_settle_report.gd, terrain_bench.gd, basin_census.gd, river_pits.gd (+ .uid) | Claude | 29 Oct | one-off analysis tools; no script, test or bake references them | none |

## Test system review, 30 Oct 2026 (Tyler, branch claude/tyler-gates-fee5f7)
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| src/worldgen/tools/test_scree.gd (+ .uid) | Tyler | 30 Oct | a report, not a test: no check, cannot fail; needs the baked tile 3,4; writes a PNG to /tmp (fails on Windows); 10 s | none (git mv back and drop the .removed suffix to restore) |

## Dave's sound fixes, 4 Nov 2026 (Jason, branch claude/jason-20261104-wind-stomach)
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| assets/audio/cooking/stomach_growl_0.ogg, stomach_growl_1.ogg | Jason | 4 Nov | Dave: "the funny sound that keeps happening is the stomach_growl. get rid of that." The growl and its hunger timer (item_sounds.watch_vitals) are removed | none |

## Docs archive, 5 Nov 2026 (MikeW, branch claude/mikew-20261105-docmap)
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| docs/HEAVY_KITS_OPTIONS.md (pointer only) | MikeW for Jamie, Sal told | 5 Nov | superseded by no kits (#292) | docs/archive/2026-11/HEAVY_KITS_OPTIONS.md |

## #524 rebake, 7 Nov 2026 (Sonny, branch sonny-20261107-river-carve-6m)
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| src/worldgen/tools/test_drainage_flow.gd (+ .uid) | Sonny, coordinator's call | 7 Nov | checks the old rule-carved channel shape ("outer bank at least 1.3x the inner bank depth"); the only red test on the #524 nine-tile rebake; planned for archive in TYLER_TEST_SYSTEM_REVIEW.md once natural rivers are on | test_drainage_small (shared fill and flow invariants) and test_drainage_natural (P2 natural rivers) |

## Faster generation, PR C, 9 Nov 2026 (Sonny, branch sonny-gen-speed-c; docs/water/generation_cost_audit.md section 4, approved by Dave: "good make it so. I approve it all.")
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| tools/rebake_check.sh | Sonny, coordinator's call | 9 Nov | ran test_drainage_fill, test_river_surface and test_head_pond_fill after a bake, which the gate runs again on the rebake PR (145 s of each bake run) | the gate's bake class: tools/test_lanes.json lists all three for baked tiles and water |

## After R6: no switches on the readers, nothing placed from the spawn, 9 Nov 2026 (Steve, coordinator; docs/water/stage_e_readers_design.md 6d and 6e, docs/water/watershed_rebuild_design.md "R6 as built")
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| src/worldgen/tools/orchard_site.gd (+ .uid) | Steve | 9 Nov | found the flat spot near the spawn for the starter orchard; the orchard by the spawn is gone | none |
Also removed inside live files (git history keeps them):
- `tile_geology.gd`: the `ores.placer_traps.on` switch and the old single placer along the whole river below an ore (the trap placers are the only placers now).
- `tile_sites.gd`: the `starter.spawn_picker.on` switch (the spawn is always picked by rule).
- `flora_placer.gd`: the spawn clearing (`CLEAR_SPAWN_M`), the starter orchard by the spawn (`ORCHARD_*`, `orchard_places`, `_orchard_items`, `orchard_ground_ok`); flora layout version 26. The NPC marker clearings stay.
- `spawn_point.gd` `town_shift`, and its use in `server_npcs.gd` (the shipped town no longer moves with the spawn), `flora_placer.gd` and `island_checks.gd`.
- `server_wolves.gd` `near_town` and `animals.json` `wolves.town_keep_m` (the town point was the spawn).
- `drainage_channels.gd` `_keep_spawn_clear` and `SPAWN_GULLY_*`, `tile_rolling.gd` `_spawn_pad` (rule-bake code that no rule switched on).
- Checks: `test_flora_density`'s starter orchard check, `test_wolf_pups`'s town keep-out check, `test_spawn_picker`'s town shift checks.

## Inventory redesign cleanup, 9 Nov 2026 (Kathleen, branch claude/kathleen-inventory-cleanup, #797)
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| src/client/ui/inventory/parchment_tooltip.gd | Kathleen, coordinator approved the cleanup plan (Dave delegated approval while asleep) | 9 Nov | the redesign (docs/ui/inventory_crafting_redesign.md section 10) replaces the parchment card; nothing loads it any more | ArtKit.card in src/client/ui/art_kit.gd (item tooltips, pinned recipe, bulk toast) and the pack's info strip |
| src/worldgen/tools/refilm_water.gd (+ .uid) | Sonny, coordinator approved (settle speed design, docs/design/settle_speed_design.md cut 2) | 9 Nov | its --film pass (the settle's film floor with min_seen_m 0 and min_km2 0 on the saved water) now runs inside the settle before the save, which gives the same bytes (cm rounding) and saves a Godot start and a tile load per tile; its level-fill and --relax modes were unused since 31 Oct and the sim's theta weighting | settle_water.gd with data/water_settle.json film min_seen_m 0, min_km2 0 (rules v13) |

## Old water hub and natural rivers, 9 Nov 2026 (Sonny, branch sonny-flags-water-old, stacked on #848; Steve's flags sweep, coordinator approved)
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| src/water/water_hub.gd (+ .uid) | Sonny, coordinator approved (flags sweep) | 9 Nov | the old water hub, run only by the server's `--water-old` switch; the game has run Dynasty water since 1 Nov and nothing else loads it | src/water2/water_hub2.gd |
| src/water2/water_choice.gd (+ .uid) | Sonny, coordinator approved (flags sweep) | 9 Nov | kept the Esc > Settings > Gameplay "Old water" switch and told the launcher to pass `--water-old`; both are gone | none (Dynasty water always) |
| src/worldgen/tools/test_water_hub.gd (+ .uid) | Sonny, coordinator approved (flags sweep) | 9 Nov | border coupling of the old hub only | test_water_hub2 and test_water_window (src/water2) |
| src/worldgen/tools/test_water_hub_small.gd (+ .uid) | Sonny, coordinator approved (flags sweep) | 9 Nov | the old hub's live set and sleep saves | its save-format check moved to src/worldgen/tools/test_water_store.gd; the hub checks to test_water_hub2 |
| src/worldgen/tools/test_water_soak.gd (+ .uid) | Sonny, coordinator approved (flags sweep) | 9 Nov | the old hub on the nine real tiles (slow and release lanes); it never ran the game's water | test_water_hub2 (the swap hub on the real starter tile) |
| src/worldgen/tile/drainage_natural.gd (+ .uid) | Sonny, coordinator approved (flags sweep) | 9 Nov | natural rivers, behind tile_rules `water.drainage.natural.enabled` (false); not baked since 30 Oct, and record tiles never reach it (docs/water/watershed_rebuild_design.md, natural rivers switch) | the island water record (tools/watershed) |
| src/worldgen/tools/test_drainage_natural.gd (+ .uid) | Sonny, coordinator approved (flags sweep) | 9 Nov | tests drainage_natural.gd only | none |
| src/worldgen/tools/test_water_small.gd (+ .uid) | Sonny, coordinator approved (flags sweep) | 9 Nov | runs the live water on natural rivers ground only | the settler's tests (test_water_settle_rules, test_head_pond_fill) and the live sim's (test_water_sim, test_dam_backup, test_water_falls, test_river_hold) |
| assets/audio/body/heartbeat_0.ogg, heartbeat_1.ogg, heartbeat_2.ogg | Steve, Dave's heartbeat order | 10 Nov | the generated lub-dub heartbeat (make_body.py) | assets/audio/heartbeat/Daggorath_Style_Heartbeat_Pulse.wav, the Daggorath pulse (docs/design/heartbeat_design.md) |

## The 2 m region that followed the player, 10 Nov 2026 (Sonny, branch sonny-water-follow-removed; the coordinator's call during Dave's playtest)
No whole files. Removed inside live files (git history keeps them; why, and what a repaired one needs: docs/water/follow_region_repair.md):
- `src/sullivan_water/live/dig_windows.gd`: `follow()`, `_wet_in()`, `FOLLOW_EDGE_M`, `FOLLOW_EVERY_MS`, the `followed` count, the "dug" mark, and the rule that a region nobody dug in closes instead of sleeping (every region is a dug one now).
- `src/water2/water_hub2.gd`: `set_players()` and its call to `follow()`.
- `scenes/terrain_server/terrain_server.gd`: the player positions given to the hub every 2 s.
- `src/worldgen/tools/test_sullivan_water_live.gd`: the four follow checks (replaced by: no dig opens no region, and the 8 m levels go out untouched).

## Tool swing whoosh, 10 Nov 2026 (Kathleen; Dave: "get rid of the swinging sound and only have the thwacking sound when it hits")
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| assets/audio/hits/hit_swing_0.ogg, hit_swing_1.ogg, hit_swing_2.ogg | Kathleen | 10 Nov | the whoosh every tool swing played, hit or miss | none: only the blow sounds (hit_sounds.hit) |
| assets/audio/make_swing.py | Kathleen | 10 Nov | generated the whoosh | none |
Also removed inside live files: hit_sounds.gd swing() with its SWING_* constants and counters, the call in held_item.gd _start_swing, the "swing" row of tools/sound_check.py, and the hit_swing rows of the sound manifest, SOUND_PACK.md and LOUDNESS.md.

## Retired Iron and Steel doorways, 13 Nov 2026
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| assets/ui/item_icons/iron_doorway.png, steel_doorway.png | Claude (BUGLIST-002) | 13 Nov | Dave: "There is no iron or steel door" / "Yes remove them please": Iron - Doorway and Steel - Doorway are retired (their .import files deleted) | none: a saved one loads as Refined - Doorway / Fortified - Doorway, which have their own icons |

## Retired clay plumbing, 14 Nov 2026
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| assets/ui/item_icons/clay_pipe.png, clay_pipe_run.png, clay_pipe_elbow.png, clay_pipe_tee.png | Claude (plumbing PR 3) | 14 Nov | Dave: "I don't think clay plumbing would make sense. We should remove clay plumbing altogether." Clay pipe, Clay - Pipe, Clay - Pipe elbow and Clay - Pipe tee are retired (their .import files deleted) | none: a saved Clay pipe loads as Clay (renames.json); stone channels and wooden pipes carry the water |
Also removed inside live files: the three clay_pipe rows of look_table.gd (their structures.json rows are kept, retired, for their state numbers), the "clay" branches of piece_look.gd conduit, the clay_pipe painter of tools/paint_item_icons.py and its rows in tools/paint_look_icons.py.

## Retired garden plot tiers, 14 Nov 2026
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| assets/ui/item_icons/thatch_garden_plot.png, stone_garden_plot.png, brick_garden_plot.png | Claude (gardening) | 14 Nov | Dave: "it would just be called gardening plot there would not be any Tiers": Thatch, Stone and Brick - Garden plot are retired (their .import files deleted) | none: a saved one loads as the Gardening plot (wooden_garden_plot, whose icon stays) |

## No GPS, 5 Dec 2026 (Claude, map marks thread, PR #2310)
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| src/client/map_pointer.gd | Claude (map marks) | 5 Dec | Kept as map_pointer.gd.removed; its .uid deleted. Dave: "we do not have gps in this game. you should be able to put markers on the map for stuff but no gps like hud markers." (R-MAP-NO-GPS) The HUD arrow and distance to a picked map mark are removed | none: marks stay on the Map page only |

## Replaced code (deleted outright, Decision 61 as clarified by Dave, 12 Nov 2026)
Code that new code replaced is deleted, not moved here. Add one row per deleted file in the same PR; `tools/merge_check.py` checks that the replacement exists and that nothing still uses the old file. Code with no replacement is an ordinary unused file: move it aside as above.
| deleted path | replaced by (path at HEAD) | who | date | why |
|---|---|---|---|---|
| src/worldgen/tools/test_buildable_looks_b1a.gd | src/worldgen/tools/test_buildable_looks.gd | Claude (testing slim-down thread) | 2026-11-22 | Dave 22 Nov 2026 testing audit: the 8 look batch tests became one test with the same 461 checks and messages |
| src/worldgen/tools/test_buildable_looks_b1bc.gd | src/worldgen/tools/test_buildable_looks.gd | Claude (testing slim-down thread) | 2026-11-22 | Dave 22 Nov 2026 testing audit: the 8 look batch tests became one test with the same 461 checks and messages |
| src/worldgen/tools/test_buildable_looks_b2.gd | src/worldgen/tools/test_buildable_looks.gd | Claude (testing slim-down thread) | 2026-11-22 | Dave 22 Nov 2026 testing audit: the 8 look batch tests became one test with the same 461 checks and messages |
| src/worldgen/tools/test_buildable_looks_b3.gd | src/worldgen/tools/test_buildable_looks.gd | Claude (testing slim-down thread) | 2026-11-22 | Dave 22 Nov 2026 testing audit: the 8 look batch tests became one test with the same 461 checks and messages |
| src/worldgen/tools/test_buildable_looks_b4.gd | src/worldgen/tools/test_buildable_looks.gd | Claude (testing slim-down thread) | 2026-11-22 | Dave 22 Nov 2026 testing audit: the 8 look batch tests became one test with the same 461 checks and messages |
| src/worldgen/tools/test_buildable_looks_b5_b6.gd | src/worldgen/tools/test_buildable_looks.gd | Claude (testing slim-down thread) | 2026-11-22 | Dave 22 Nov 2026 testing audit: the 8 look batch tests became one test with the same 461 checks and messages |
| src/worldgen/tools/test_station_looks_c2.gd | src/worldgen/tools/test_buildable_looks.gd | Claude (testing slim-down thread) | 2026-11-22 | Dave 22 Nov 2026 testing audit: the 8 look batch tests became one test with the same 461 checks and messages |
| src/worldgen/tools/test_structure_looks_c3c4.gd | src/worldgen/tools/test_buildable_looks.gd | Claude (testing slim-down thread) | 2026-11-22 | Dave 22 Nov 2026 testing audit: the 8 look batch tests became one test with the same 461 checks and messages |
| src/worldgen/tools/test_trunk_cutting.gd | src/worldgen/tools/test_fell_autosplit.gd | Claude (wood thread) | 2026-11-16 | Dave 16 Nov 2026: a tree falls already in logs; the hand-cut trunk path it tested is deleted, the fall test covers what replaced it |
| src/client/copper_rock_look.gd | src/client/ore_rock_look.gd | Claude (copper rocks thread) | 2026-11-17 | renamed when tin rocks joined copper (Dave 17 Nov 2026, cassiterite photo); same meshes, one material per ore |
| tools/copper_rock_view.gd | tools/ore_rock_view.gd | Claude (copper rocks thread) | 2026-11-17 | the picture tool now shows copper and tin rocks |
| src/client/join_page.gd | scenes/server_pick/server_pick.gd | Claude (server pick page thread) | 2026-11-19 | Dave 19 Nov 2026 approved the server pick page (docs/design/SERVER_PICK_PAGE.md): it replaces the one-box join page in client-only builds |

## Core rulebook consolidation — 15 Nov 2026

Dave approved the four-rulebook structure in Clauda Optimization. This is limited to core-policy consolidation; the wider draft cut list remains a proposal. Original text is recoverable from reachable source commit `dd566834db6496d0d8d2bb2a6bf2b9cb1ec882aa`. All six source paths below remain as short temporary redirects; no document is deleted in this change. Retirement integrated through [PR #1164](https://github.com/DSul3791/DynastyALWL/pull/1164), merge `75b7d2191ad8f4bbb1966ef9a90e5dfe10f61dbe`. GitHub records `merged_at = 2026-11-15T20:36:21Z`; expiry is exactly 168 hours later, `2026-11-22T20:36:21Z`. These timestamps apply only to the six redirects below, not the wider cut list. Existing deletion enforcement remains in force pending the separately reviewed expiry implementation. Live Claude project settings/private copies: SYNC PENDING.

| Original path | Source blob | Preserved authority | Retirement / expiry |
|---|---|---|---|
| `docs/ai-team/DECISION_AUTHORITY.md` | `74784f27f47cc2aeef0ba9798f05102d2a30da09` | `docs/ai-team/CONSTITUTION.md` | retired `2026-11-15T20:36:21Z`; expiry `2026-11-22T20:36:21Z` |
| `docs/ai-team/DOCUMENT_AUTHORITY.md` | `8479456d6ee8fbfa2f720de9a368e90f721e72a9` | `docs/ai-team/CONSTITUTION.md` | retired `2026-11-15T20:36:21Z`; expiry `2026-11-22T20:36:21Z` |
| `docs/ai-team/ROLE_CATALOG.md` | `c3acf10c8388c5d22a1287f48259ac1ec281b51f` | `docs/ai-team/WORKFLOW.md` | retired `2026-11-15T20:36:21Z`; expiry `2026-11-22T20:36:21Z` |
| `docs/ai-team/SESSION_LIFECYCLE.md` | `1ec4dc4d750217b82df19b2c5c24174414761fec` | `docs/ai-team/WORKFLOW.md` | retired `2026-11-15T20:36:21Z`; expiry `2026-11-22T20:36:21Z` |
| `RULES.md` | `e4b80e5f85b8f5a6c76c40bb6e49845212b98f5c` | `docs/ai-team/WORKFLOW.md`; docs/PONYTAIL_RULES.md (code); CONSTITUTION.md (authority); TEST_GATES.md (testing) | retired `2026-11-15T20:36:21Z`; expiry `2026-11-22T20:36:21Z` |
| `docs/START_HERE.md` | `7710fb17f8ed653810a5f8177777828d25ebc525` | `README.md` | retired `2026-11-15T20:36:21Z`; expiry `2026-11-22T20:36:21Z` |

Preservation/reader receipts: independent review PASS on exact tree `09c989473285abefb6dc9a2454fa331aac272a79`; [merge-guard run 43758894969](https://github.com/DSul3791/DynastyALWL/actions/runs/43758894969) succeeded. Installed agent/skill/current launcher readers use the four owners; two changed upload ZIPs match their sources. The checker rejects revived legacy routing; historical citations and deletion-test fixtures are not runtime readers. All 33 reviewed file blobs match the actual integration tree despite concurrent unrelated asset changes. Package checks and all eight isolated regression cases passed again on the merged dev tree. No source content is deleted, no retirement obligation is waived, and no gameplay/player validation is claimed.

## Spade renamed Shovel, 16 Nov 2026 (Dave: "rename the icons to shovel and fix the internal code to shovel")
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| wooden_spade.png, stone_spade.png, iron_spade.png, steel_spade.png | Claude, PR #1182 | 16 Nov | renamed with their items (same pictures) | assets/ui/item_icons/*_shovel.png |
| hit_spade_soil_0.ogg, hit_spade_soil_1.ogg, hit_spade_soil_2.ogg, hit_spade_stone_0.ogg, hit_spade_stone_1.ogg, hit_spade_stone_2.ogg, hit_spade_wood_0.ogg, hit_spade_wood_1.ogg, hit_spade_wood_2.ogg | Claude, PR #1182 | 16 Nov | renamed with the shovel tool class (same sounds) | assets/audio/hits/hit_shovel_*.ogg |

## No doused torch, 16 Nov 2026 (Dave: "There should be no such thing as a doused torch")
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| assets/ui/item_icons/torch_doused.png, assets/ui/item_icons/improved_torch_doused.png | Claude, doused-torch PR | 16 Nov | their items are retired: a torch that goes out stays the same torch (docs/design/TORCH_TREE_SAP.md) | the torches' own icons |
| assets/audio/cooking/eat_crunch_0.ogg | Claude, hold-E eating PR | 17 Nov | eating food makes no sound (Dave 17 Nov: "doesnt need sound for eating remove the sound") | none |
| assets/audio/cooking/eat_crunch_1.ogg | Claude, hold-E eating PR | 17 Nov | eating food makes no sound (Dave 17 Nov: "doesnt need sound for eating remove the sound") | none |
| assets/audio/cooking/eat_crunch_2.ogg | Claude, hold-E eating PR | 17 Nov | eating food makes no sound (Dave 17 Nov: "doesnt need sound for eating remove the sound") | none |
| assets/audio/cooking/eat_soft_0.ogg | Claude, hold-E eating PR | 17 Nov | eating food makes no sound (Dave 17 Nov: "doesnt need sound for eating remove the sound") | none |
| assets/audio/cooking/eat_soft_1.ogg | Claude, hold-E eating PR | 17 Nov | eating food makes no sound (Dave 17 Nov: "doesnt need sound for eating remove the sound") | none |
| assets/audio/cooking/eat_soft_2.ogg | Claude, hold-E eating PR | 17 Nov | eating food makes no sound (Dave 17 Nov: "doesnt need sound for eating remove the sound") | none |

## No pickup animation, 18 Nov 2026 (Dave 17 Nov: "I would like the player character to stop waving his arms when picking up stuff. its just not necessary.")
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| src/worldgen/tools/test_gather_clip.gd, src/worldgen/tools/test_gather_clip.gd.uid.removed | Claude, commit cd69d5f5 (copy added by the main-readiness PR) | 18 Nov | it tested only the first-person gather clip, which was deleted with the pickup animations | none |

## Trees fall already in logs, 16 Nov 2026 (Dave 16 Nov 2026; commit 6303ef01)
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| tools/trunk_view.gd, tools/trunk_view.gd.uid.removed | Claude, commit 6303ef01 (row added by the main-readiness PR) | 16 Nov | pictures tool for the hand-cut trunk, which was removed when trees started falling already in logs | none |

## Raised cistern id renamed, 21 Nov 2026 (Dave 21 Nov 2026: "I want the code to have to correct name also")
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| assets/ui/item_icons/stone_raised_cistern.png | Claude, Raised cistern rename PR | 21 Nov | the Raised cistern's id is raised_cistern (wood and copper, not stone); its icon moved with it | assets/ui/item_icons/raised_cistern.png |

## Snare draw tool, 22 Nov 2026 (Dave 22 Nov 2026: no server work for a set snare; the draw is gone)
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| src/worldgen/tools/snare_odds.gd, snare_odds.gd.uid | Claude, snare rework PR | 22 Nov | analysis tool for the snare draw (rabbits pulled in from 30 m), which no longer exists: snares roll only when an animal passes | none (test_traps.gd checks the pass rate) |

## In-game Report a problem, 22 Nov 2026 (Dave 22 Nov 2026: "the testers will not be reporting a problem from the game. They will be doing it on the Github period"; #1574)
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| src/client/problem_report.gd, problem_report.gd.uid, src/worldgen/tools/test_problem_report.gd, test_problem_report.gd.uid | Claude, first-hour thread | 22 Nov | in-game report file and bug-form button (#1567), against the plan: testers report on GitHub only | DynastyALWL-QA issue forms (bug.yml, idea.yml) |

## Old test players' page, 23 Nov 2026 (Dave 23 Nov 2026: his own Caddy web server on dell-gameserver-01, the page is the site's front page)
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| tools/make_testplayers_page.ps1, deploy/testplayers/Caddyfile, compose.web.yaml (HOSTING.md archived in docs/archive/2026-11/) | Claude, packaging thread | 23 Nov | made and hosted the page in a /dynasty/testplayers/ folder on a web server we would set up; Dave set up his own, with its own login | tools/make_testplayers_site.ps1, deploy/testplayers/SERVER.md |
| deploy/testplayers/index.html, deploy/testplayers/site.css | Claude, packaging thread | 23 Nov | the "Opening soon" front page and its look, a stand-in until the testers' own pages were merged (#1609) | deploy/testersite/site/index.html and css/dynasty.css; /download/ now uses dynasty.css |

## Hob's old lesson voice line, 23 Nov 2026 (coordinator ruling for Dave: the lesson fee is reputation-priced, so the line names no number)
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| assets/audio/npc_voice/hob/15286205.ogg | Claude, trade loop thread | 23 Nov | voice of "Three stones for the lesson. Now count with me.", a line no longer in hob.json (a Trusted player pays 2 stones) | assets/audio/npc_voice/hob/a91dee27.ogg ("A few stones for the lesson. Now count with me.") |

## Old starter tool textures, 5 Dec 2026 (#2269: the 7 starter tools swapped for their 1k-texture copies)
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| assets/tools/starter/stone_axe_Image_1.png | Claude, models thread | 5 Dec | full-size PNG texture of the first starter tool model | the 1k JPEG textures beside the model (assets/tools/starter/stone_axe_Image_*.jpg) |
| assets/tools/starter/stone_axe_Image_2.png | Claude, models thread | 5 Dec | full-size PNG texture of the first starter tool model | the 1k JPEG textures beside the model (assets/tools/starter/stone_axe_Image_*.jpg) |
| assets/tools/starter/stone_hammer_Image_1.png | Claude, models thread | 5 Dec | full-size PNG texture of the first starter tool model | the 1k JPEG textures beside the model (assets/tools/starter/stone_hammer_Image_*.jpg) |
| assets/tools/starter/stone_hammer_Image_2.png | Claude, models thread | 5 Dec | full-size PNG texture of the first starter tool model | the 1k JPEG textures beside the model (assets/tools/starter/stone_hammer_Image_*.jpg) |
| assets/tools/starter/stone_knife_Image_1.png | Claude, models thread | 5 Dec | full-size PNG texture of the first starter tool model | the 1k JPEG textures beside the model (assets/tools/starter/stone_knife_Image_*.jpg) |
| assets/tools/starter/stone_knife_Image_2.png | Claude, models thread | 5 Dec | full-size PNG texture of the first starter tool model | the 1k JPEG textures beside the model (assets/tools/starter/stone_knife_Image_*.jpg) |
| assets/tools/starter/stone_pickaxe_Image_1.png | Claude, models thread | 5 Dec | full-size PNG texture of the first starter tool model | the 1k JPEG textures beside the model (assets/tools/starter/stone_pickaxe_Image_*.jpg) |
| assets/tools/starter/stone_pickaxe_Image_2.png | Claude, models thread | 5 Dec | full-size PNG texture of the first starter tool model | the 1k JPEG textures beside the model (assets/tools/starter/stone_pickaxe_Image_*.jpg) |
| assets/tools/starter/torch_Image_1.png | Claude, models thread | 5 Dec | full-size PNG texture of the first starter tool model | the 1k JPEG textures beside the model (assets/tools/starter/torch_Image_*.jpg) |
| assets/tools/starter/torch_Image_2.png | Claude, models thread | 5 Dec | full-size PNG texture of the first starter tool model | the 1k JPEG textures beside the model (assets/tools/starter/torch_Image_*.jpg) |
| assets/tools/starter/wooden_hoe_Image_1.png | Claude, models thread | 5 Dec | full-size PNG texture of the first starter tool model | the 1k JPEG textures beside the model (assets/tools/starter/wooden_hoe_Image_*.jpg) |
| assets/tools/starter/wooden_hoe_Image_2.png | Claude, models thread | 5 Dec | full-size PNG texture of the first starter tool model | the 1k JPEG textures beside the model (assets/tools/starter/wooden_hoe_Image_*.jpg) |
| assets/tools/starter/wooden_shovel_Image_1.png | Claude, models thread | 5 Dec | full-size PNG texture of the first starter tool model | the 1k JPEG textures beside the model (assets/tools/starter/wooden_shovel_Image_*.jpg) |
| assets/tools/starter/wooden_shovel_Image_2.png | Claude, models thread | 5 Dec | full-size PNG texture of the first starter tool model | the 1k JPEG textures beside the model (assets/tools/starter/wooden_shovel_Image_*.jpg) |

## Rock text, 26 Dec 2026 (Plan rock sizes across the world, PR #3106)
| path (under proposed_removals/) | who | date | why | replaced by |
|---|---|---|---|---|
| assets/audio/inner_voice/*/416b859d.ogg, b69f491b.ogg (8 voice sets, 16 files) | Claude, rock sizes thread | 26 Dec | old rock_hammer / rock_pick guide lines said "boulder" (Dave 25 Dec: rocks are smaller than him, boulders bigger) | a4a537f7.ogg, d7533d2b.ogg in the same sets ("rock") |
