# Meshy asset pipeline
**Status: APPROVED by Dave 4 Dec 2026** (decision card "Approve the Meshy asset workflow in the report?" -> "Approve as written", project thread "Integrate Meshy into the asset pipeline"; report: https://claude.ai/artifact/71sevoLdCK9PCwcH2QcE4R). Owner: the `asset-developer` agent (`.claude/agents/asset-developer.md`). Install record: `MESHY_INSTALL.md`. Credits: `MESHY_LEDGER.md`.

Dave's plan: Meshy **Ultra** (CA$140 a month, 4 Dec 2026): 8,000 credits a month, reset 00:00 UTC on the 1st, no roll-over; API and MCP included.

## Rules
- **Never remake** an asset or model already made (R-ASSET-NO-REMAKE, Dave 4 Dec 2026: "I do not want you to remake any assets or models we have already made. but you have my full support to make any models we approve going forward."). The crow with the raised wing is an existing model: not remade unless he asks. A new model starts only after Dave approves it.
- A finished Meshy task is not a correct asset. Every model is checked from every side and fixed in rounds before anyone calls it done; animals get extra care (anatomy, rig, gait).
- No credit is spent without Dave's approval in the ledger. While testing: every paid job. Later: a budget per batch. A redo, an extra stage or a second variant is a new cost.
- No key in chat, code, commits or repository files. Sign-in: the claude.ai Meshy connector (`https://mcp.meshy.ai/mcp`, OAuth) or `meshy auth login --device` (Dave approves in his browser).
- Nothing is installed on Dave's PC or David4 for this unless Dave asks. Cloud threads run the pinned CLI and Blender (`bpy`) in their own container; no Godot in the cloud.
- Models enter the repository only through Lane A by Git LFS, glb with its .import file, on Dave's written OK; an approved model is never overwritten without it. Every item looks like what it represents and stays under its triangle budget. There is no fixed cap for made models yet (the 300 in `test_look_table.gd` is for code-built looks); each brief states the budget per tier (`ART_DIRECTION.md`, asset budget table) and the coordinator confirms it.
- Good enough is the standard (R-CORE-GOOD-ENOUGH): fix what a player would notice, not every small flaw; a paid redo always asks first. The coordinator sequences asset work against R-CORE-ROADMAP.

## Steps (one asset)
1. **Brief.** From the coordinator's assignment: the design doc and RULINGS lines, the item or animal data, real size, the triangle limit, Dave's pictures. Write route + estimate (price list in the skill's `references/delivery.md`; `meshy make --dry-run`).
2. **Dave's yes on cost**, logged in the ledger.
3. **Reference picture** (3 to 9 credits) when no good photo exists; judged against the brief before any model.
4. **Model.** Items and props: one picture, smart topology at the face budget. Animals and large pieces: up to 4 views (multi-image, CLI). Download only after the preview passes; Meshy links expire in 2 days, so save to `/mnt/project-files/assets/<asset>/` at once.
5. **Check** with `tools/assets/glb_inspect.py`: pictures from 6 sides and above, triangles vs cap, size in metres, lowest point on the ground, forward facing, materials, texture sizes, bones, clips. Look at the pictures. Fix (retexture, remesh, Blender edit) and check again; a paid redo goes back to step 2.
6. **Rig and animate.** Through the hosted connector: `check_rigging` says whether the model can be rigged and as what (humanoid or quadruped), then `rig_model` with that type, then `animate_model` with `list_animations` actions of that type (a quadruped never gets a `text_to_motion` clip). The CLI 0.8.9 `rigging` command takes humanoids only. If the connector cannot rig an animal, Dave rigs it on Meshy's website or the agent builds the rig and gaits in Blender. Every clip is checked from the side at several frames (the agent renders them in Blender: `glb_inspect.py` itself shows the rest pose only) (the real animal's gait, no foot sliding, tail and head).
7. **LODs and collision** in Blender (free): 2 to 3 lower levels and a simple collision shape, checked again.
8. **Ledger and provenance**: task ids, prompts, pictures used, credits, checks and their pictures.
9. **Dave's OK on the final pictures**, then Lane A brings it in by LFS (a new asset folder first gets its pattern in `.gitattributes`, as for `assets/animals` and `assets/props`, so no model is committed as a plain file); the owning item or animal thread wires it; Godot look check on Lane A; normal review and dev gate.
