# Clan land and keeps (TODO G13)

Status: slices 1 to 4 built, one PR (24 Dec 2026, town thread; re-reviewed by Plan Method v1.1: /mnt/project-files/design/G13_CLAN_LAND_PLAN.md, 17 passes). Pass changes: a claim keeps 10 m (`land_clear_m`) from other players' things; the refusal says "Ask one of them to invite you."; Pay 7 days / Pay up to 30 days; upkeep to a town (item 4) built. First written 22 Dec 2026. One independent review of this plan; its fixes are in. The coordinator gave the job and answers design questions for Dave (Dave, 22 Dec 2026: "I also told you to pick or answer for me last night"). Every number and pick below is Claude's pick, open to Dave's change.

TODO G13: "A clan claims land, builds a hall and pays upkeep. Exists: clans and chat (R-SOCIAL-CLANS)."

## What exists

- Clans (R-SOCIAL-CLANS): `src/stream/server_clans.gd`, saved in `clans.json`. Members and elders. Only elders invite. The Clan page is in the Journal (L).
- Building near others (R-BUILD-PLACE-FREE, rule): a permanent thing (building piece, foundation, station, smelter or forge, mine shaft, bridge) is refused within 10 m of another player's permanent things, unless both players are in one clan (`server_items.gd` `_others_near`). Fires, furniture and chests are always free.
- Towns (`server_town.gd`): a town flag reserves its land; the built circle is `radius_m` (200 m).
- The starter camp: Edda and Hob's camp (`ServerNpcs.town_point()`).

## The design

### Slice 1: claim land (built in the first PR)

1. A clan elder stands on the land and presses **Claim land here** on the Clan page. The claim is a circle round the elder: 30 m radius (`chat.json` `land_r_m`). The land is kept in the clan's record in `clans.json` (`clans[id]["land"]`).
2. A clan holds one claim. An elder can press **Give up the land**. After a claim or a give-up, the clan waits 5 real minutes (`land_gap_s`) before its next claim.
3. A clan with no members left loses its land. Land of a clan with no member in the game for 30 real days (`land_lapse_days`) lapses.
4. The server refuses a claim when:
   - the circle overlaps another clan's land;
   - the circle comes within a town's built circle (`radius_m`);
   - the centre is within 200 m of the traders' camp tree (`land_camp_m`) or in a camp keep (caravan wagons too), so new players always have land to build on;
   - something owned by a player outside the clan stands in the circle: any owned structure (a tent, a bed, a chest, a building piece). A laid fire has no owner, so it does not refuse a claim.
5. On clan land, only clan members place a permanent thing (the R-BUILD-PLACE-FREE list: building pieces, foundations, stations, smelters and forges, mine shafts, bridges). A player outside the clan is told "This is the land of the clan <name>. Only its members build here." An admin in admin mode may. A town crew may not (24 Dec review pick): Pax skips clan land in his site search.
6. A town's built circle that grows over clan land ends the protection there. The town's own rules hold.
7. Fires, furniture, chests and other free things stay free everywhere (R-BUILD-PLACE-FREE).
8. Things of a removed member stay where they are. Clan mates own each other's things already (R-BUILD-CLAN-OWN).
9. The Clan page shows the land to every member: its size, who claimed it, and if the player stands on it now. It gives no place or direction (R-MAP-NO-GPS). Slice 2 puts the land on the map.
10. One check serves every path: `server_items._others_near` asks `server_clans.land_why`. So placing (`_place`), mine shafts (mouth and middle) and bridges (every 5 m from ramp end to ramp end) all refuse the same way, and the ghost of a piece that asks the server (`_wheel_ask`) shows red. Mine shaft and bridge ghosts do not ask the server yet: they show the refusal on the click.

### Slice 2: the clan hall (second PR)

1. An elder stands under a built roof on the clan's land and presses **Make this our hall** on the Clan page. The server asks the cover (`cover_at` 1.5 or more: a built roof, or a cave). A later press moves the hall.
2. A hall makes the land bigger: 30 m to 60 m radius (`land_hall_r_m`), round the same centre, if the bigger circle passes the claim checks. If not, the hall is made and the clan is told why the land cannot grow. A later press tries again.
3. The map shows the clan's land to its members: a dashed circle with "Land of <clan>", on their own map page only. The Clan page sends the centre for this; no HUD pointer (R-MAP-NO-GPS).
4. Shortcut: a hall is not checked again when its roof comes down. Slice 3 upkeep can ask the roof each game day.

### Slice 3: upkeep (third PR)

1. Land costs copper each real day (a game day is one real hour, too short for a bill): 2 copper a day for 30 m (`land_upkeep`), 6 a day with a hall's 60 m (`land_hall_upkeep`). Two town meals cost 16 copper, for scale.
2. Any member pays at the Clan page from their purse (**Pay 7 days**, **Pay up to 30 days**): at most 30 days ahead (`land_most_days`).
3. When the paid days run out, the land is "unkept": the protection stops, and every member is told once. The buildings stay. Paying again keeps the land again. Unkept land still holds its place: another clan cannot claim over it, so the old clan can always pay again. Land with no member in the game for 30 days lapses (slice 1).
4. A new claim comes with 7 paid days (`land_paid_days`). Land claimed before upkeep gets the same 7 days when the world loads.
5. When a hall grows the land, the days paid at 2 copper cover a third as many days at 6 copper. A member who comes into the game hears if the upkeep is unpaid or has 2 days or fewer left.
6. Where the copper goes: nowhere yet (it leaves the game). A later step can pay it to a town.

### Slice 4 (22 Dec 2026, reviewed once; items 1 to 3 built, item 4 planned)

Ranked by what a player feels most. Items 1 to 3 touch only `server_clans.gd` (and one wiring line for its owner). Each is one small PR after slices 1 to 3 merge.

1. **Border words.** A player who walks onto kept land of another clan is told once: "You enter the land of the clan <name>." A member is told "You enter your clan's land." The server checks online players once a second (`tick`, a few clans: cheap). Enter at `r`, leave at `r` + 5 m, and one line per player per land in 5 minutes, so walking along the edge does not repeat it. The state clears in `forget_peer`. Words only at the border: no HUD pointer (R-MAP-NO-GPS).
2. **Upkeep warning.** Members are told once when 2 days of upkeep are left (a flag in `land`, as `unkept`). Today the first word comes after the protection stops.
3. **Hall roof check.** Every real hour the server asks the cover at the hall's saved x, y, z (`cover_at`, 1.5 or more), only when a player is within 150 m (a cave or tunnel roof is known only near players; a roofless hall stays while everyone is away). An elder who comes into the game hears of a missing roof. No roof: the elders are told. No roof on the next check too: the hall is lost, the land goes back to 30 m, upkeep back to 2 copper a day (no refund), and the clan is told. A hall saved without a height is not checked until it is made again. Closes the slice 2 shortcut.
4. **Upkeep to a town** (built 24 Dec). Land inside a town's reserved land (`reserve_m`) pays its upkeep into the nearest such town's funds (`server_town.pay_in`); the clan chat names the town.

Not picked:
- **Wake at the hall** after passing out. It widens R-CORE-COLD ("camp, temple or starter spawn"); `warmth.json` says a player's own bed is not used and the wake spot must be warm. A cold hall with no fire loops the pass-out, and a pass-out on purpose becomes a free trip home. Only with Dave's ruling, and then only with a lit fire at the hall and never for a pass-out under rock or `/unstuck`.
- Guests who build without joining (the clan invite does this); a banner or marker item (no invented items); more than one land a clan.

## Not in this plan

- Clan land in PvP zones (no PvP zones exist yet).
- Taking down or opening another player's things: owner rules exist already (clan mates count as one person).
- A new item (a banner or marker): no invented items. The claim is made from the Clan page.
- A new RPC: the Clan page already sends a kind and a text (`clan_act`), and the page is a Dictionary. Two new kinds, `CLAN_CLAIM` (10) and `CLAN_UNCLAIM` (11), so `PROTOCOL_VERSION` goes to 195. Client and server ship in one build.
- A new ruling line: clan land is a G13 design pick, not a Dave ruling. It adds to R-BUILD-PLACE-FREE and does not change it.
