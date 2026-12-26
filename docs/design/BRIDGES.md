# Bridges

Dave, 5 Dec 2026: "in our design docs we have discussed how to make bridges we need to do that now" (R-BUILD-BRIDGES). This page gathers what was written and decided, and what is built. Category: [Construction](categories/CONSTRUCTION.md).

## Where the design comes from
- **Building tiers plan s7** (Dave 22 Oct 2026, 15:55 and 15:57 UTC; `docs/archive/old_branch_plans/BUILDING_TIERS_PLAN.md`): bridge blueprints in 5 m, 10 m and 20 m, per tier. Each blueprint is a whole bridge: the deck, a sloping ramp at BOTH ends and its own supports where the span needs them. 2 m wide. A ford (shallow stepping stones) is terrain and needs no piece. Ramps and supports go into the ground: a ramp keeps its 1 in 6 slope but is as long as the terrain needs, running down until it meets the ground and 1 m on into it; supports (trestle, crib, pier) run from the deck down through water and mud to the ground and 1 m into it. Costs are per metre of deck, of ramp and of support height, so a bridge over a gully costs more but is never refused for its shape. Washed-out wooden bridges drop half their wood downstream. The server refuses only when the deck is under flood height + 0.5 m (the river depth + 1 m until floods exist), a support foot stands in fast water, or a ramp end or support foot lands where another structure stands.
- **Dave's answer, 24 Oct 2026 16:04 UTC** (`docs/mirror/design/QA_ANSWERS_24OCT.md`, "bridge-ramp-cap"), asked to cap a ramp at 40 m: "No because whatever size we decide to make the ramps should allow people to flexibility of putting them on awkward terrain, or whatever they need so make the poles 5 m long from the bottom of the bridge floor and make the ramps go down to whatever that same height is". Newer, so it replaces the 40 m cap and the 12 m lift: supports reach at most 5 m below the deck and a ramp falls at most 5 m.
- **Dave, 24 Oct 2026** ("wl-bridges", same file): yes to "low plank bridges and fords can be washed out in floods, high stone bridges with piers survive".
- **Dave, 25 Oct 2026**: big things are "blueprints on the hammer, just like the bridge" (`docs/mirror/design/CRAFTING_STATIONS_RULE.md`).
- Not approved, not built: the town planner and road builder choosing where bridges go, a "dynamic bridge blueprint that fits the gap", causeways (`Design_Ideas_Unapproved.md`); the open questions on maximum span, kinds and upkeep of NPC roads (`DESIGN_IDEAS.md` question 31).

## The tier table (plan s7) and today's tier names
The plan's six tiers were renamed by the 10 Nov 2026 ladder. The thread's mapping, PROVISIONAL and open to Dave's change (BRIDGE-1):

| Today | Plan row | Deck per metre (and per metre of ramp) | Support | Max free span | Sizes | Load | In a flood |
|---|---|---|---|---|---|---|---|
| Crude | 1 Basic (log and rope) | 1 log + 3 sticks + 4 twine | none | 5 m | 5 m only | 300 kg | washes out when the deck is wet or flow over 2 m/s |
| Rustic | 4 Log | 2 logs + 4 wooden pins | log crib every 6 m: 6 logs per m of height | 6 m | 5, 10, 20 | 1,500 kg | holds to 0.5 m over the deck and 3 m/s |
| Refined | 3 Fine wood (2 Plank folds in) | 2 lumber + 6 Copper nails or better | lumber trestle every 5 m: 4 lumber + 12 Copper nails or better per m of height | 5 m | 5, 10, 20 | 800 kg | washes out (deck wet or flow over 2.5 m/s) |
| Sturdy | 6 Mason | 3 cut stone blocks + 1 mortar | mason pier every 10 m: 6 cut blocks + 4 mortar per m of height | 10 m | 5, 10, 20 | 6,000 kg | holds to 1.5 m over the deck and 5 m/s |

The plan's Cobblestone row and Superior, Engineered and Fortified bridges wait until Dave asks for them.

## How it works (built)
- **Placing** (hammer, category Bridges): aim at the near end of the deck and look across; the bridge runs the way you look, turned to the nearest 15 degrees. The deck rests on the higher bank (0.3 m over it, or its own thickness where that is more: the Sturdy deck 0.4 m); the wheel raises it 0.25 m a notch, up to 5 m. The ghost is red with its reason where the server would refuse (`PlacementRules.reason_text` bridge_ends, bridge_bank, bridge_drop, overlap, camp, far).
- **Shape** (`src/shared/bridge_rules.gd`, one rule for the ghost and the server): a ramp at each end runs out at 1 in 6 until it meets the ground and 1 m on; refused where a ramp would fall more than 5 m first, where the ground between the deck's ends rises into its underside, or where no ground is known under an end. The server works the ramps out again from its own ground (saved digs and fills included) and keeps the two lengths on the bridge; every player is sent them and draws the same bridge (`src/stream/server_bridges.gd`).
- **Sizes and supports**: Crude 5 m only; Rustic, Refined and Sturdy at 5, 10 and 20 m (ten blueprints). A deck longer than its tier's free span (6, 5 and 10 m) stands on as few supports as keep every span within it, evenly spaced (`BridgeRules.support_spots`): Rustic 10 m one crib, 20 m three; Refined the same in trestles; Sturdy 20 m one pier in the middle. Each support runs from the deck's underside to the ground and 1 m in; refused (bridge_deep) where one would reach more than 5 m below the deck. The server keeps the heights on the bridge with the ramps, and every player draws them.
- **Over water**: the deck's underside must stand over the water by the flood height (the water + 1 m, the plan's stand-in until floods exist) and 0.5 m more, 1.5 m in all (bridge_low; raise it with the wheel); the server alone also refuses a support whose foot stands in water running faster than its tier holds (bridge_current: Rustic 3, Refined 2.5, Sturdy 5 m/s, the plan's flood column). Reading "the river depth + 1 m" as the water's surface + 1 m is the thread's pick, PROVISIONAL (BRIDGE-2). The ghost knows the water but not its speed.
- **Cost**: blueprints.json "per_m" times the deck and both ramps, plus "support_per_m" times the supports' total height, rounded up (`BridgeRules.bill`); a take-down gives that back, wear repairs and rubble follow it. The list shows "cost", the deck alone.
- **Look** (`src/client/bridge_look.gd`): Crude round logs lashed with twine; Rustic cedar logs pinned, on log cribs; Refined smooth boards on stringers between hand rails, on lumber trestles; Sturdy grey cut stone with low parapets, on stone piers; Rustic squared cedar timbers on log stringers. Deck, ramps, rails, parapets and supports are solid. Good enough placeholders; no Meshy model.
- **In the way** (`server_bridges._in_the_way`, the ghost the same): standing pieces and fires; trodden path (`path_patch`) is not in the way (26 Dec 2026, Lane A 870be9a0: the town road's own path at a ramp end refused its bridge).
- **Town crews** (`server_items.crew_place_site`): a bridge is laid at the fewest wheel steps that clear bridge_low and bridge_bank (`server_bridges.crew_lift`), as a player raises the ghost until it turns green (Lane A 870be9a0: at lift 0 both Mountain Rd bridges were given up).
- Not saved in building plans (a plan replays pieces from their middle; a bridge is laid from its near end).

## Still to build
1. Load limits and flood wash-out, once floods exist in the game.
