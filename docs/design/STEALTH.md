# Stealth

Dave, 3 Dec 2026 (R-SKILL-STEALTH in `docs/RULINGS.md`): a Stealth skill that grows by sneaking, and animals and villains that see you only when they look your way and nothing hides you. Every number is in `data/animals/animals.json` `senses` (the `stealth_skill_note` explains each); the skill is `data/items/skills.json` `skills.stealth`, practised by the action `sneak`.

## How an animal senses a player (server_animals `_sense_factor`)
The player seems `distance / factor` away; the species' notice (alert_m), flee (spook_m) and watch (watch_m) ranges are compared with that.
- Wind and scent, a run, rustling undergrowth and loud work are as before.
- Stance: crouching and crawling shrink the factor. Stealth runs it from `crouch_factor` / `lie_factor` at Stealth 1 to `stealth_crouch_factor` / `stealth_lie_factor` at 100.
- Eyes (`_seen_share`, 0 to 1). A calm or staring animal (grazing, walking, resting, watching) sees only inside `view_deg` round the way it faces (birds `bird_view_deg` 340; a species row's own `view_deg` wins: bandits 180; a wolf pack watches all round as one). A trunk (`trunk_m` round each tree of 4 m and more), a boulder that stands above the sight line, or a wall within `hide_reach_m` of the player hides them completely. Crouched in bushes, ferns or tall grass a player is `brush_hide_crouch` as visible, crawling `brush_hide_lie`. Ground in the way, tree crowns and fog work as before.
- Unseen, only ears and nose are left: `blind_factor`, which Stealth lowers to `stealth_quiet` of it at 100 (quieter in general, standing too; the undergrowth rustle as well).
- Close by (`always_notice_m`) cover and facing do not help: it hears you. For a crouching or crawling player Stealth shrinks that to `stealth_close_share` of it at 100.
- A staring animal (or a bandit standing watch, who faces the road) is held to the same view and cover; one that stares turned to the player when it noticed them. One fleeing, warning or fighting keeps the eyes it had (ground and crowns), so chases and fights are not changed, and for `wary_s` (30 s) after a flight it looks all round: a chased bear keeps an eye behind it. Facing and cover are for players only: animals hear, smell and see a dog as before. Rabbits see nearly all round (their row's `view_deg` 340).

Rough results for a deer (notice 60 m, flee 35 m): a crouched beginner in its view is noticed at 24 m and it runs at 14 m (as before); at Stealth 100 at 9 m and 5 m; from behind or hidden a master reaches about 3 m, a crawling beginner about 8 m.

## Light
Day, dusk and night change how well each kind's eyes see a player, and a carried torch or lantern makes a player very visible at night (Dave 5 Dec 2026, R-ANIMAL-EYES-LIGHT): [Animal eyesight](ANIMAL_EYESIGHT.md), `senses.eyes`.

## Practice
`_sneak_check`: a crouching or crawling player inside a calm wild animal's or a bandit's notice range, who would have been noticed standing (same wind, cover, noise and Stealth) but is not, earns one Stealth practice, at most once every `sneak_xp_s` per player. Tame animals, companions, trapped animals and Hob's horses give none. The first one completes the goal "Sneak up on a wild animal" (`starter_goals.json`, event `sneaked`).

## Not done
Goblins use their own senses (`server_goblins.gd`) and do not read Stealth yet. Wolves read Stealth and cover through the pack brain but give no practice. Head-down grazing and look-up scans are not modelled: a calm animal's view is the way it faces.

## Clothes
What a player wears changes how far off they are sensed (Dave 5 Dec 2026, R-CLOTH-STEALTH-GEAR; [Stealth gear](STEALTH_GEAR.md)): `_gear_factor` multiplies the factor above by the loudest worn piece's noise for the stance (nothing standing still, unless the outfit is quiet), or, while the watcher sees the player, by the outer layer's look when that carries farther; bandits read the look by day or night. Capped at `data/items/clothing.json` stealth.cap (0.6 to 1.6). Rows and values: clothing.json `stealth`; sums: `src/shared/gear_stealth.gd`.
