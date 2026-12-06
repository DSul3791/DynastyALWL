# Ghosts in ruins

Status: merged to dev (#2081), not yet played. Code `src/stream/server_ruins.gd`, numbers `data/npcs/ruins.json`, test `src/worldgen/tools/test_ruin_ghosts.gd`.

## What Dave asked for (30 Nov 2026, project chat)

- "what about watching for ghosts or exploring ruins only at night to meet the ghostly inhabitants" (making the night worth staying up for; R-CORE-NIGHT: no shorter night).
- "all of them but prioritize"; "make sure to add something in the goals list for each of these as you build them".
- The coordinator's plan (30 Nov 2026, agreed for Dave): ghosts only seen at night; they show where something is buried, tell what happened there and want something put right. No new models or items for the first cut; copper the game already uses.

## How it works

- **Ruins.** One chance per `cell_m` square (`share` of them), at a spot fixed by the world seed; none within `start_clear_m` of the starter town point (never the spawn) or `tribe_clear_m` of a goblin tribe camp. When a player comes within `lay_m`, the ruin is laid at its spot or the first spot on rings of `slide_m` that fits: dry, rising no more than `rise_max_m` across its 9 x 7 m, no cave mouth within `cave_clear_m`, no building within `building_clear_m`, no wall in a tree trunk (a tree may grow inside it). Four turns are tried at each spot. A cell where nothing fits has no ruin. The spot is saved (`ruins.json` in the server store); the pieces are not.
- **Its look.** An 8 x 6 m roofless stone house from existing pieces: a Stone arched doorway always, the other 13 wall stretches each a stone wall, a stone window, a low stone fence (fallen to waist height) or a gap, and some corner pillars, all by the seed. Set 0.15 m into the ground. They are transient pieces marked `ruin`: never saved, never taken down ("These old stones have stood for a hundred years. They will not come loose."), laid again each run when a player comes near.
- **Finding one.** Edda's "Any old ruins about?" says which way and how far the nearest ruin lies from her post (eight compass words, half kilometres). A laid ruin shows on the map as a broken-walled house marked "Ruin" once surveyed.
- **The ghost.** An NPC (`server_npcs.gd add_ghost`, outfit `ghost`) standing in the middle of the ruin from `night_from_hour` to `night_to_hour`, hidden by day. The client draws the human body pale and see-through with its own faint light and no shadow, fading in over 3 s and out over 10 s (dawn, or where it led someone). It is silent, never fights, and nothing can hurt it.
- **Talking (E, text only).** Its story is one of `stories` by the seed: who it was ("I was Aldric, the miller..."), then what keeps it there ("I hid my savings... Follow me and I will show you where."). Show me: it glides at `glide_mps` to a spot `cache_m` off at a seeded bearing on dry ground, stopping to wait facing a player more than `wait_m` behind, stops `point_m` (3 m) short of it, turns and points at it for `point_s` (6 s), and fades: "The pale figure points at the ground and fades. Dig there with a shovel." Each story's ghost is drawn as its own body, height and width (`stories` "body", "height", "width"; R-WORLD-GHOSTS). It stands in its ruin again `gone_s` later.
- **Digging.** A shovel dig within `find_m` of that spot by a player it led pays the story's copper once ("You dig up a clay pot of old coins: 30 copper."). Other players must be led themselves.
- **Putting it right.** Talked to again after the find, it thanks the player and is at rest for them: it is no longer sent to that player. Others still meet it. The steps are dialogue flags with that ghost (`npc_flags.json`): led, found, rest.
- **Goals.** "Meet a ghost in a ruin at night" (event `ghost_met`, on hearing who it was) and "Dig up what a ghost showed you" (event `ghost_dug`), both stage start.

## For Dave (provisional, adjust after play)

| # | Choice | Value |
|---|---|---|
| GHOST-1 | How many ruins | one chance per 1.5 km square, about a third of the squares |
| GHOST-2 | Kept clear | 800 m from the starter town point, 400 m from goblin tribe camps |
| GHOST-3 | When it shows | 20:30 to 05:00 game time |
| GHOST-4 | Its look | the human body, pale blue-white, 35% see-through, its own faint light |
| GHOST-5 | Where its thing is | 20 to 50 m from the ruin's middle |
| GHOST-6 | Reward | 20 to 40 copper by story, once per player per ghost |
| GHOST-7 | Following | it glides at 1 m/s and waits for a player more than 15 m behind |
| GHOST-8 | After leading | gone 60 s, then back in its ruin |

## Known limits

- shortcut: the ruin is made of player building pieces (good enough for a first cut); a ruined-cottage model from Meshy would look older. Dave can make one if he wants (about 8 x 6 m, roofless, walls 1 to 2.5 m, 5k triangles, .glb, 2K texture).
- The ghost walks with the body's walk clip while it glides; no floating pose.
- A world reset that takes world items does not lay a ruin again until the next server start.
- The ghost speaks in text only (no voice clips).
- Edda names the nearest seeded spot; a spot whose ground turns out not to fit (water, steep, a wood on every ring) has no ruin, and she names it until someone has been near enough for the server to find that out. Then she names the next.
- One player at a time is led: another player's "Show me" waits until the ghost comes back.
- Hidden for a player at rest only once the next rows are sent (within a second).
