# Night life: night animals and night plants

Dave, 30 Nov 2026: "can we come up with some that would require the night time ... there are nocturnal creatures we could add, there could be fruit trees that only ripen at night but are sour if picked in the day time". Then: "all of them but prioritize them. remember we can make model meshes using meshyai". The night is part of the game (R-CORE-NIGHT, no shorter night). This design covers the night animals and night plants; night jobs, night fishing, traps, stars and ghosts are other threads.

## Built (first cut, no new models)
- **Night plum** (flora.json id 165, `night_plum`): a fruit tree on the plum (cherry) model with dark purple fruit, in temperate and mixed forest and grassland, fruiting summer and autumn. Picked after sunset it gives Night plums; picked by day the same press gives Sour night plums and the player is told why (drops.json `fruit_tree.night_plum.day_item`, `server_items._gather_fruit_tree`). Night is the real sun at the tree's row (`sunrise_at`, the animals' sun).
- **Night flowers**: every flower with flora.json `time_of_day: "night"` (Owlpetal, Nightcrown, Mournbloom) is drawn shut by day (its petals have alpha 0 and the petal shader leaves them out while it is light) and can be picked only after sunset; by day the player is told it is shut. Dusk flowers (Duskmallow, Gloaming star) are unchanged.
- **Glowing mushrooms**: the Lumencap glows its own blue-green at night and not by day (fungus shader `night_glow`, no lights, so no cost on Low).
- **Moths and bats**: two more kinds in the ambient critters (client only, no server state): moths flutter over meadows and woods at night, bats hunt in fast loops 3 to 8 m up from dusk, most over water; none in winter (bats hibernate) or rain.
- **Goals**: Pick sweet night plums (5), Find a glowing Lumencap, Pick Owlpetals at night (starter_goals.json, after the fire goal).
- Night animals already in the game with real models and night hours (animals.json `active`): fox, raccoon, rat, mink, lynx, puma, boar, beaver, frog, goblins. Their values already follow the real animal, so they are unchanged.

## Tawny owl (Dave's own Meshy model, 30 Nov 2026)
- Model: assets/animals/tawny_owl/tawny_owl.glb, slimmed from his 50.6 MB file to 4.4 MB (six owl clips kept, the human clips and metal map dropped, textures 1024; perch made upright and squat, glide level with flat wings). Species 53, models.json row.
- Behaviour (animals.json `tawny_owl`, server_flight `perch` with `hunts`): one owl at a time per player, woods only. By day it roosts in a tree and stays up. At dusk and night it sits 6 m up, drops onto prey 8 to 25 m off, eats it on the ground and flies up to another tree by itself. A player within 9 m sends it off. Its flight is silent (not in the take-off sounds).
- Sound: its sharp ke-wick when it first sees a player (creature_sounds `tawny_kewick`). The far hooting in the night woods stays ambient_life.gd's `owl_hoot`, so the owl makes no natural calls of its own and the two never double up.
- Goal: Spot a tawny owl at night (within 25 m after sunset, `sighting_goal` -> terrain_server `_sighting_tick`, once a second per player). Test: test_owl_hunt.gd.

## Waiting for Dave's models (Meshy)
1. European badger, about 75 cm long; walk, trot, run, sniff and dig, look, lie, die. About 8,000 triangles.
2. Hedgehog, about 25 cm; walk, sniff, curl into a ball, die. About 4,000 triangles.
All .glb, 2K textures at most. They join animals.json with night `active` rows when the models land through Lane A.

## Provisional choices (coordinator may change by play-test)
- NL-1: night is sunset to sunrise at the plant's row; night flowers and night plums use the same test.
- NL-2: sour night plums 45 kcal, sweet 70; 60 g each (a real plum); sweet keep 96 game hours, sour 120.
- NL-3: Lumencap glow 0.9 at night, under the glow threshold so it reads blue-green, not white.
- NL-4: the far dots of a night flower still show its petal colour by day (shortcut: they are a shared material; revisit if Dave notices).
