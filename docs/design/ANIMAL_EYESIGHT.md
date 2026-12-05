# Animal eyesight by day and night

Dave, 5 Dec 2026 (R-ANIMAL-EYES-LIGHT in `docs/RULINGS.md`): "animals are all different some see better in the day and some better at night. that is a fact. We need some starting numbers that you can make up using reasonable numbers from the community on the internet. we can adjust them over time as needed."

**These are starting numbers.** They come from the real-animal facts below and are meant to be tuned in play. The table is in one place: `data/animals/animals.json` `senses.eyes`.

## What was there before
Before this change (checked on dev bbbde4e6), the time of day and torches made no difference to how animals and bandits noticed a player (`server_animals._sense_factor`). Time of day changed only which animals were out (`active`) and the bandits' night routine. A torch or fire kept animals away (R-ANIMAL-FIRE) but did not make the player easier to see.

## How it works
- Each species has a kind of eyes (`senses.eyes.species`). Each kind has a value for `day`, `dusk` and `night` (`senses.eyes.kinds`). 1.0 means its eyes are at their best, so the notice ranges in the species rows (`alert_m`, `spook_m`, `watch_m`) stay the best-light ranges.
- The period comes from the real sun of the animal's own row (`period_now`, the same windows as the `active` rows). Dawn counts as `dusk`: it runs from an hour before sunrise to two hours after, and dusk runs from sunset to three hours after.
- The value multiplies only the eyes part of noticing (`_seen_share`). Ears and nose are left alone: in the dark an animal falls back toward its ears-and-nose range (`blind_factor`), just as it does when a player is hidden. Within `always_notice_m` the dark does not help, because the animal hears you there.
- Only calm animals are affected (grazing, walking, resting or staring). An animal that is fleeing, warning or fighting keeps its eyes, so chases and fights do not change, the same rule Stealth follows. Dogs are sensed as before. A kind missing from the table, such as goblins (which use their own senses), sees the same at every hour.
- Bandits use the human row. A night watchman looking out into the dark notices a standing player at roughly half his day range.

Rough effect for a standing player in plain view, as the notice distance in that light compared with the day distance. A crouching player gets the same share on top of their stance.

| Kind | Day | Dusk/dawn | Night | Species |
|---|---|---|---|---|
| day_bird | 1.0 | 0.6 | 0.1 (noticed at about 42%) | songbirds, grouse, pheasant, crow, chicken, guineafowl |
| waterfowl | 1.0 | 0.8 | 0.35 (58%) | duck, goose, seabird |
| owl | 0.85 | 1.0 | 1.0 | tawny owl |
| human | 1.0 | 0.7 | 0.3 (55%) | bandit |
| deer | 1.0 | 1.0 | 0.75 (84%) | deer, moose, elk, kangaroo, goat |
| day_grazer | 1.0 | 0.9 | 0.55 (71%) | horse, donkey, cow, camel, bighorn, mountain goat, chamois, pronghorn, wildebeest |
| pig | 1.0 | 0.85 | 0.5 (68%) | boar, warthog |
| big_cat | 0.9 | 1.0 | 1.0 | lynx, puma, lion, leopard, tiger, cat |
| canid | 1.0 | 1.0 | 0.9 | wolf, fox, dog, hyena |
| bear | 1.0 | 1.0 | 0.85 | bear, black bear |
| small_night | 0.9 | 1.0 | 1.0 | raccoon, rat, mink, beaver, honey badger |
| rabbit | 1.0 | 1.0 | 0.85 | rabbit |
| big_herbivore | 1.0 | 0.9 | 0.6 | elephant, rhino, mammoth, buffalo |
| water_night | 0.9 | 1.0 | 1.0 | alligator |
| seal_frog | 1.0 | 1.0 | 0.8 | seal, frog |

How the shares are worked out: the noticed distance scales with `blind + (1 - blind) x value`, where `blind_factor` is 0.35. A night value of 0.1 gives 0.35 + 0.65 x 0.1 = 0.415.

## Why these numbers (thread's picks, open to Dave's change)
- **Night is meant to be interesting, and the game does not want you dead.** Night hunters (cats, wolves, foxes, alligator, owl) keep their full eyes at night. They do not get better than their day ranges, so night predators become no more dangerous than they are today. Day animals and bandits get easier to slip past in the dark, which is what makes sneaking and hunting at night worth trying.
- **1.0 is the best an animal's eyes can do.** No kind's value goes above 1, so in the dark without a torch nothing notices a player from farther away than it did before this change. A night animal's slightly lower day value stands for daylight glare and the poor detail a rod-heavy eye has.
- **Dusk and dawn** are full strength for the dawn-and-dusk animals (deer, rabbits, cats, canids), since that is the light their eyes are built for.

## Sources (read 5 Dec 2026)
- Deer: rods far outnumber cones, a tapetum, strong blue sensitivity in low light, red-green colour blindness. [Penn State Deer Research, "The eyes have it"](https://www.deer.psu.edu/the-eyes-have-it/); [Wildlife Online, deer vision](https://www.wildlifeonline.me.uk/animals/article/deer-overview-senses-vision).
- Deer see about 20% of human detail. A tawny owl sees about 2.7 times better in the dark than a dark-adapted human, and owls have no tapetum. Rabbits are reportedly about 6 times better than humans in low light. Badgers and cats have a tapetum, and foxes have plenty of both rods and cones. [Countryfile, "Night vision"](https://www.countryfile.com/wildlife/animal-night-vision).
- Cats detect light 6 times dimmer than humans can, with about 5 times the rods and pupils about 50% larger. All domestic animals except pigs have a tapetum, which costs some daylight detail. Acuity: horse 20/33, dog 20/75, cat 20/150. [dvm360, "Vision in dogs and cats"](https://www.dvm360.com/view/vision-in-dogs-and-cats).
- Bears have day detail similar to ours, about 10 times our rods and a tapetum, and gather about 50 times the light. [OutdoorHub, bear eyesight](https://outdoorhub.com/?p=408026).
- Day birds: about 80% of their receptors are cones, small birds are "effectively forced to be diurnal", and kestrels roost at night. Owls have large tubular rod-packed eyes, and a tawny owl has about 56,000 rods per mm². [Wikipedia, "Bird vision"](https://en.wikipedia.org/wiki/Bird_vision).
- Eyeshine in general: [The Nature Conservancy, "Why do some animals' eyes glow"](https://blog.nature.org/2026/04/14/why-do-some-animals-eyes-glow-in-the-dark-the-science-of-eyeshine/).
- Kinds with no figure of their own were placed by family. Waterfowl, the big herbivores, seals and frogs are judged from general accounts: elephants and rhinos have poor eyes and trust smell, ducks and geese feed by moonlight, and frogs see in very dim light.

## Torches and lanterns
Dave, 5 Dec 2026, answering "Should night and torches change what animals and bandits see?": "Yes. using a torch makes you very visible."
- A player carrying a burning torch or lantern (the same report that makes wolves keep off, `server_items.torch_burning`) is seen by every kind at least `senses.eyes.carried_light` for the light now: dusk 1.2, night 1.5. By day it changes nothing.
- Over 1 means seen from farther than by day. At night a torch bearer in plain view is noticed at about 1.3 times the day range (0.35 + 0.65 x 1.5), up to the `far_factor` cap. A deer that notices a standing player at 60 m by day and about 50 m in the dark notices a torch bearer at about 80 m. A bandit watchman notices one at about 33 m against about 14 m for a player in the dark.
- Lanterns count too (thread's pick: a carried flame is a carried flame). Standing by a campfire without a torch is not counted (thread's pick: Dave named the torch).
- A torch does not undo cover or facing: an animal looking away, or a trunk, rock or wall between, still hides the bearer from its eyes.
- Bandits' eyes go by the real sun of their row like the animals' (their sleep and watch routine keeps its fixed hours).
- The game still does not want you dead: the torch also keeps animals out of its 9 m keep-off (R-ANIMAL-FIRE), so being seen does not mean being attacked.

## Not modelled
Moonlight and moon phase, clouds, and the extra night darkness of deep forest: the tree-crown loss is the same at every hour.
