# Finding south by the stars

Status: in a PR to dev, not yet played. Code `src/client/day_cycle.gd` (star sphere, named stars), `src/client/sky_clouds.gd` (drawing), `src/client/star_reading.gd` (looking at the Cross), `src/stream/server_items.gd` `stars_read` (the goal), test `src/worldgen/tools/test_stars.gd`.

## What Dave asked for (30 Nov 2026, project chat)

- Night things to do, "all of them but prioritize"; among them "stars for finding north". "make sure to add something in the goals list for each of these as you build them".
- The coordinator's plan: on a clear night the player can find north and fix their place on the map. The world sits at 57 S, so the true sky there is drawn: the Southern Cross and its two pointers, where they really are. There is no pole star in the south; the Cross shows the pole.

## How it works

- **The sky turns.** The star field (the old random stars and the named ones) now sits on a star sphere that turns with the local sidereal time, worked out from the game hour and day of the year (`star_sphere`, `sun_right_ascension`). The sky's south pole stands 57 degrees up in the south; every star wheels round it once a day. At 57 S the Cross never sets: it stands between about 27 and 85 degrees up all night, every night of the year.
- **The named stars.** Acrux, Mimosa, Gacrux, Delta and Epsilon Crucis (the Cross) and Alpha and Beta Centauri (the pointers), at their real right ascension and declination, drawn clearly bigger and brighter than the rest, with a faint halo (`NAMED_STARS`, sky_clouds.gd named_star_light). Clouds hide them as they hide the others.
- **Reading it.** On a clear night (cloud under 0.5 and the stars at least half seen through it), a player out in the open (nothing solid between the eye and the Cross: a roof, rock or a trunk) who keeps the Cross within 10 degrees of the middle of the view for 2 s, with it at least about 4.5 degrees up, is told once a game night: "The Southern Cross. Follow its long arm four and a half times its length to the dark pole of the sky, then straight down to the ground: that way is south. North is behind you." Text only.
- **The goal.** The client then sends `ACT_STARS` (inventory action 88). The server counts it for the goal "Find south by the Southern Cross" (event `stars_south`, after the fire goal) only between 20:00 and 05:00, with the cloud at the player under 0.55, the player not under rock, and once a night per player. Nothing else is given.
- **Fixing your place.** The map already shows where the player is; this gives the direction to hold it the right way up.

## For Dave (provisional, adjust after play)

| # | Choice | Value |
|---|---|---|
| STARS-1 | Which stars are named | the Cross (5) and the two pointers |
| STARS-2 | How long to look | 2 s, within 10 degrees |
| STARS-3 | When it counts | 20:00 to 05:00, cloud under 0.5 (client) / 0.55 (server, the margin for weather differences), out under the sky, once a night |

## Shortcuts

- shortcut: the star sphere is set on the sky each weather step (4 s), so the stars move in small jumps of about 0.4 degrees; a smooth turn would set it every frame. Any extra cost of redrawing the sky that often is not yet measured on Lane A.
- shortcut: the named stars are drawn only within about 21 degrees of Acrux (one dot product for the rest of the sky), to keep the sky cheap at Low on a GTX 1050; not yet measured.
- Planets, the Milky Way, star names on hover and the moon's 5 degree tilt are left out.
