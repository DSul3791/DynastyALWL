# Meshy integration — install record
**Status: INSTALLED in the repository on Dave's approval 4 Dec 2026** ("Approve as written", see `MESHY_PIPELINE.md`). Nothing installed on Dave's PC, David4 or the laptop.

## What and where
| Piece | Where | Notes |
| --- | --- | --- |
| Agent `asset-developer` | `.claude/agents/asset-developer.md` | One more team agent under CLAUDE.md and the constitution. |
| Meshy skill `meshy-3d-generation` | `.claude/skills/meshy-3d-generation/` | Vendored from github.com/meshy-dev/meshy-3d-agent release 0.9.8 (MIT, `LICENSE`), read in full: text only, no scripts. Changed only by the Dynasty note at the top of SKILL.md. |
| Meshy skill `meshy-3d-printing` | `.claude/skills/meshy-3d-printing/` | Same release, whole pack as Dave asked; used only if he asks for a physical print. The pack's third skill, `meshy-openclaw`, is for the OpenClaw app, not Claude: not taken. |
| Check tool | `tools/assets/glb_inspect.py` | Blender (`bpy` 5.3, pip) in a cloud container; Cycles on CPU (EEVEE needs a GPU). Tested 4 Dec on Hob's wagon and the alligator. |
| Meshy CLI | not in the repository | Run pinned: `npm exec --yes --package=meshy-cli@0.8.9 -- meshy ...` (Node 22.12+; cloud has 22). |
| Hosted MCP server | Dave's claude.ai account, custom connector `https://mcp.meshy.ai/mcp` (OAuth), connected 4 Dec 2026 | 19 tools seen 4 Dec: animate_model, check_rigging, create_upload, download_model, get_balance, get_task, image_to_3d, image_to_image, image_to_relief, list_animations, list_tasks, multi_image_to_3d, remesh_model, rig_model, text_to_3d_preview, text_to_3d_refine, text_to_image, text_to_motion, texture_model. Threads started after the connection see them. No `.mcp.json`, plugin or hook: the package checker still refuses those. |
| Local MCP server (npm) | not installed | Needs the raw API key in a settings file; the CLI covers its extra tools. |

Cloud network: `api.meshy.ai` and `mcp.meshy.ai` are blocked in the cloud environment until allowed under Project settings, Cloud environment, Allowed domains. Until then the CLI only does dry-run estimates there.

## Upstream file hashes (sha256, as fetched 4 Dec 2026)
    0c8a63aac1e85d23e6fb4bd21df652c10e2cdd9004bdf17266c7d3122de251b4  .claude/skills/meshy-3d-generation/references/animation.md
    f348ddf9c4870f95ae91a70d31757aa8ea47b11ec421357edf0bd0e726262f64  .claude/skills/meshy-3d-generation/references/delivery.md
    76f30d2c01c39f1f86703f0bafe60f4a90313efd3f49f3d1a768ac7d83737c7a  .claude/skills/meshy-3d-generation/references/pipelines.md
    161652c08fb7bd7445d71bd4e46140fa04795737ba97f28844a6562a48dfb7ac  .claude/skills/meshy-3d-generation/references/setup.md
    dab23324c6269f1e9a9abf89fabe8faa3293404c11bd5259d3b5f26723b071ee  .claude/skills/meshy-3d-generation/references/troubleshooting.md
    bf61fd9b652c7c4a4fd4f1254bd3c4c72616ae6347ad09728bab5b4c8bd6e6d5  .claude/skills/meshy-3d-generation/references/visual-hosts.md
    b1646c47cf3e86567c0ed08a81b28cad7ee7c47e4df6bcbff78547324b6d9613  .claude/skills/meshy-3d-generation/LICENSE
    c15a81a142ec7857bac697f0442c8a1f1f3dd52de22b36b83c1aa2ffcb28aa73  upstream SKILL.md (before the Dynasty note)
    cc4e7b68065f43227ea4f505c6d7b168c5179f18d291c1d92866b1dd70bfe4bf  .claude/skills/meshy-3d-printing/references/creative-lab.md
    f348ddf9c4870f95ae91a70d31757aa8ea47b11ec421357edf0bd0e726262f64  .claude/skills/meshy-3d-printing/references/delivery.md
    fe78856bc816d573346e95b74fb53810d2eeba493e650695c2b8ede2b95272d7  .claude/skills/meshy-3d-printing/references/printing.md
    161652c08fb7bd7445d71bd4e46140fa04795737ba97f28844a6562a48dfb7ac  .claude/skills/meshy-3d-printing/references/setup.md
    dab23324c6269f1e9a9abf89fabe8faa3293404c11bd5259d3b5f26723b071ee  .claude/skills/meshy-3d-printing/references/troubleshooting.md
    bf61fd9b652c7c4a4fd4f1254bd3c4c72616ae6347ad09728bab5b4c8bd6e6d5  .claude/skills/meshy-3d-printing/references/visual-hosts.md
    67b001693456e8dc546369c19e812d1407c4db836140c8e6bc479bacdb1b8e9d  upstream printing SKILL.md (before the Dynasty note)

Upgrade: fetch the new release, compare against these hashes, read the changes, keep the Dynasty note, update the hashes and the `MESHY_SKILL_VERSION` pin in `tools/check_ai_team_package.py`.

## Undo
Delete `.claude/agents/asset-developer.md`, `.claude/skills/meshy-3d-generation/` and `meshy-3d-printing/`, their Cowork ZIPs, `tools/assets/glb_inspect.py` and this folder; set the checker back to 8 agents and 10 skills and drop its Meshy block; take R-ASSET-NO-REMAKE's check out only if Dave retires the ruling. Dave removes the connector at claude.ai/customize/connectors and revokes it on meshy.ai (Settings, Profile, Authorized apps).
