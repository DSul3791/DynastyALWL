# Town economy: price audit and money plan

**Status:** plan and audit, not built. Dave 19 Dec 2026 asked for it; he said yes to the price pattern and the animal formula (Q8, Q9) and set the anchor rule. Dave answered Q1 to Q7 on 19 Dec: yes to Q1, Q2, Q4, Q5, Q6 and Q7; no to Q3 (the town also sells raw stone).

**Related documents:** [Town planner and worker system: design plan](TOWN_WORK_SYSTEM.md) (the town stages; this document gives its numbers) · [Trade and coins category](categories/TRADE_AND_COINS.md) · [First-day economy](../ECONOMY_FIRST_DAY.md) (the picking rule that prices gathered goods) · [Coins and price anchors](../mirror/items/COINS.md).

**Price workbook:** [town_economy/price_catalogue.xlsx](town_economy/price_catalogue.xlsx): every item, tame animal and extra service with its wholesale, town-pays and retail price. The Anchor sheet, cell B2, holds the anchor price; every price follows it. The scripts that made it are in the project files (economy folder).

**Source for the audit:** origin/NPCs_Useful_Branch at b461c8f4. Writing standard: ASD-STE100 Simplified Technical English. The live working copy is the Claude Doc https://claude.ai/artifact/TSzKD97ztvTmg6kSDhwwxw; this file is the record in the repository.

The town pays its workers and earns 20% when every price follows one pattern: gathered goods keep their picking value, logs, ore and flint cost the town labour, and each made good is (inputs + skill fee) x 1.2. Four rule fixes are also needed: the town sale price, a vendor buy limit, the vendor coin floor and the stone lot price (stone sells by the lot of 60, F2). This plan sets one price chain from a worker's meals to the player's shop price. It adds detail to the Money and Town economy sections of the [Town planner and worker system: design plan](TOWN_WORK_SYSTEM.md) and does not change its stages. All numbers are from origin/NPCs_Useful_Branch at b461c8f4. Writing standard: ASD-STE100 Simplified Technical English.

## Terms

All prices are in copper. 1 bronze = 10 copper. 1 silver = 100 copper. A game day is 1 real hour.

| Term | Meaning |
| --- | --- |
| Value | The `value` of an item in items.json. The current shops calculate all prices from it. |
| Worker-day | One worker on one work day (7 AM to 6 PM game time). |
| Cost price (C) | What one unit costs the town: worker wages, tool wear and the manager and planner share, divided by the units made in a worker-day. |
| Wage | The copper a worker gets each work day: two meals plus pocket money. |
| Wholesale price (W) | The price the town charges a vendor or a town shop. W = C x 1.2. |
| Retail price (R) | The price a vendor or a town shop charges a player. R = W x 1.2 for raw goods, then the supply and demand factor. |
| Worker price | The fixed price a town worker pays at a town shop. It is between W and R. |
| Purse | The coins a vendor holds. |
| Floor | The coin amount a vendor always refills to. Dave's rule, from the town plan. |
| Faucet | A place where new coins come into the world. |
| Sink | A place where coins leave the world. |

## Current prices

The shops now calculate every price from the item value. A stranger with no charisma or luck pays value x 1.3 (rounded up). The vendor pays a player value x 0.55 (rounded down), minus 3% for each unit already sold of that item. The town manager gets value x 0.5 (rounded), with no demand drop. Shelf supply moves the retail price by 0.85 to 1.2.

### Food (two meals a day)

| Item | Seller | Value | Retail |
| --- | --- | --- | --- |
| Roasted forage | Hob | 6 | 8 |
| Trail bread | Marga | 11 | 15 |
| Hearty pottage | Marga | 12 | 16 |
| Roast meat | Marga | 14 | 19 |
| Fish stew | Marga | 14 | 19 |
| Oat cakes | Marga | 15 | 20 |
| Hunter's stew | Marga | 16 | 21 |

There is no inn. Marga is the only seller of full meals. A breakfast (trail bread, 15) and a dinner (hunter's stew, 21) cost 36 a day.

### Tools for town jobs

| Tool | Value | Retail | Seller | Durability (uses) |
| --- | --- | --- | --- | --- |
| Stone - Axe | 20 | 26 | Hob | 900 |
| Copper - Axe | 40 | 52 | Ithren | 1,800 |
| Bronze - Axe | 60 | 78 | nobody | 2,500 |
| Iron - Axe | 100 | 130 | nobody | 3,750 |
| Stone - Pickaxe | 35 | 46 | Durgrim | 4,500 |
| Copper - Pickaxe | 55 | 72 | Durgrim | 9,000 |
| Iron - Pickaxe | 120 | 156 | nobody | 14,000 |
| Wooden - Hoe | 15 | 20 | nobody | 2,025 |
| Stone - Hoe | 30 | 39 | nobody | 4,050 |

An axe loses 1 use for each blow on a tree, stump or log. No vendor sells a hoe.

### Raw goods the town brings in

| Item | Weight (kg) | Value | Vendor pays a player | Town gets now | Retail |
| --- | --- | --- | --- | --- | --- |
| Log (plain, shop stock only) | 18 | 4 | 2 | 2 | 6 |
| Birch log | 15 | 24 | 13 | 12 | 32 |
| Spruce or Scots pine log | 18 | 32 | 17 | 16 | 42 |
| Oak, beech, maple, walnut or mahogany log | 22 | 48 | 26 | 24 | 63 |
| Stone | 0.5 | 1 a lot of 60 | 1 for 60 | 1 for each stone | 1 for 60 |
| Flint | 0.3 | 2 | 1 | 1 | 3 |
| Copper ore or tin ore | 1.5 | 6 | 3 | 3 | 8 |
| Iron ore | 1.5 | 5 | 2 | 3 | 7 |
| Bog iron ore | 1.2 | 3 | 1 | 2 | 4 |
| Coal | 0.5 | 4 | 2 | 2 | 6 |
| Copper or tin ingot | - | 15 | 8 | 8 | 20 |
| Iron ingot | - | 30 | 16 | 15 | 39 |
| Lumber | - | 8 | 4 (Hob: 1 for 3) | 4 | 11 |
| Hardwood board | - | 12 | 6 (Hob: 1 for 2) | 6 | 16 |
| Cut stone block | - | 25 | 13 | 12 | 33 |

A felled tree drops species logs (birch, spruce, oak and the rest), not the plain Log.

### Vendor purses

| Vendor | Purse cap | Refill a game day | In the town sell list |
| --- | --- | --- | --- |
| Hob | 300 | 100 | yes |
| Edda | 150 | 50 | yes |
| Cadoc, Tobin, Marga, Durgrim, Kesska, Ithren | 200 each | 70 each | yes |
| Wren (beast master, R-TRADE-BEAST-MASTER) | 400 | 120 | yes |
| Skritch (goblin camp) | 120 | 40 | no |
| Total of the town sell list | 1,850 | 640 |  |

A player purchase adds coins to the purse only up to the cap. Coins above the cap are lost.

### Town settings now (data/npcs/town.json)

| Setting | Now |
| --- | --- |
| Start funds | 2028 (`start_funds`: 6 days of the pre-sale crew wages x 1.3) |
| Wages a work day | Tom 40, Pax 30, each of 3 workers 20: total 130 |
| Work days | 5 in each 7-day week, no wage on a day off |
| Sales | Up to 20 logs a day from 10 AM, to the vendor with the fullest purse |

## Audit findings

Nine current prices or rules do not fit Dave's price chain. F1, F2 and F5 must be fixed before the miners start (town plan stage 5).

| No. | Finding | Effect | Fix in this plan |
| --- | --- | --- | --- |
| F1 | A worker wage (20) is less than two meals at Marga (36). Tom 40 and Pax 30 are below the skilled-work anchor in items/COINS.md (60). | Workers cannot buy their meals. | Meals re-priced from their inputs: two meals cost 16. The current worker wage (20) then fits (The price chain). |
| F2 | The town sale ignores the sale lot. The town gets 1 copper for each stone. A player gets 1 copper for 60 stones. | Miners would make the town rich from stone. | The town sale uses the lot and the wholesale price. |
| F3 | The town sale has no demand drop. A player sale drops 3% for each unit. | The town gets a better price than a player for the same goods. | The town sale uses a vendor buy limit, not a demand drop (Vendor coins). |
| F4 | Species logs are worth 24 to 48. The plain Log is worth 4. A log costs a worker about 3 in time (Worked example). | 20 logs a day give the town 240 to 480. Wages are 130. The town gets rich from logs, and players get 13 to 26 for each log. | Log values from the labour cost (question Q1). |
| F5 | The town and the players sell into the same vendor purses: 1,850 cap, 640 refill a game day. | The town can take all vendor coins. Players then cannot sell. | Vendor buy limit for town goods (Vendor coins). |
| F6 | Coins a player pays above the purse cap are lost. | Vendors cannot save. Dave's floor rule is not in the code. | Floor rule (Vendor coins). |
| F7 | Vendor shelves refill from nothing. Vendors do not use the goods they buy. | Goods the town sells to vendors stop there. Dave's chain needs vendors to make tools from them. | Vendors restock from bought goods (Town processing). |
| F8 | Stone sells at 1 copper for 60 (30 kg). | A miner's stone has almost no sale value. | The town sells raw stone by the lot (Dave, Q3: no to town-kept stone) and uses what its roads and buildings need. |
| F9 | Hob pays 1 copper for 3 lumber (value 8 each) and 1 for 2 hardwood boards (value 12 each). One spruce log saws into 6 lumber. | Sawn wood sells for less than the log. | One re-price of the wood ladder: log, lumber, board, firewood (question Q1). |

Not verified: the ore to ingot ratio of the smelters (structures.json `smelt`). The retired recipe was 3 copper ore (18) for 1 copper ingot (15). If that ratio is still true, ore is worth more than the ingot. Check it before town plan stage 5.

## The anchor price

One flexible price sets every other price: the wholesale price of a basic meal (roasted forage, 6 copper now). Dave set this rule on 19 Dec 2026.

Why: a food vendor gathers food in the woods and cooks basic meals. A vendor makes stone tools. That work feeds and equips a worker. The worker cost then sets the price of each good the worker brings in, and of each good made from those goods.

The chain gives the same pattern at any anchor value. When the anchor doubles, every price doubles. The anchor sets the size of the coins in the world, not the balance between goods.

| Step | Value now | Rule |
| --- | --- | --- |
| Basic meal, wholesale (anchor) | 6 | Set by Dave. Flexible. |
| Basic meal, retail | 8 | W x 1.2 |
| Two basic meals (M) | 16 | Breakfast + dinner |
| Worker wage | 20 | M x 1.2 |
| Stone - Axe, retail | 14 | Its inputs + skill fee, x 1.2, x 1.2 |
| Axe wear a logger day | 3.1 | Lasts 4.5 days at 200 blows a day |
| Logger worker-day cost | 31.4 | Wage + wear + overhead |
| Softwood log, wholesale | 3.1 | Day cost / 12 logs, x 1.2 |
| Everything else | - | Inputs + skill fee, x 1.2 (Price catalogue) |

In the workbook, the anchor is cell B2 on the Anchor sheet. All prices in the workbook follow that cell.

### Start and upgrades

1. A new worker starts with two basic meals a day and stone tools.
2. Better meals: when the town margin over the last 7 days is 20% or more, the manager raises the meal level one step. The wage then goes up to the price of the better meals x 1.2.
3. Better tools: the manager buys the next tool tier when the funds hold 7 days of wages plus the tool price. A copper tool lasts two times longer than stone, and a smith can mend it.
4. Later: workers save their pocket money and buy their own better gear.

## The price chain

Every town price comes from the price of a worker's two meals. Each step adds 20%. Do the steps in this sequence.

1. Meals (M): add the retail price of one breakfast and one dinner. Two basic meals at the anchor retail price: M = 8 + 8 = 16. Two Marga meals now cost 15 + 21 = 36.
2. Worker wage: M x 1.2, rounded up. Tuned: 20 (16 for meals, 4 pocket money). This is the current worker wage.
3. Manager and planner wages: M x 1.67 for the manager (27) and M x 1.4 for the planner (23).
4. Tool wear (T): for each worker, divide the retail price of the main tool by the work days it lasts. The town pays for tools directly from the funds, not from the wage. T is in the cost so that the goods pay for the tools.
5. Overhead (O): divide the manager and planner wages by the number of workers on duty that day.
6. Cost of a worker-day (D): wage + T + O.
7. Cost price (C) of a good: D divided by the units of that good one worker brings in on one work day.
8. Wholesale price (W): C x 1.2. The town sells to vendors and to town shops at W. The town makes 20% on its costs.
9. Retail price (R): a vendor or a town shop sells raw goods at W x 1.2. For a made good: R = (W of all inputs + the maker's labour) x 1.2.
10. Market move: R then moves with supply and demand (the current shelf factor 0.85 to 1.2, and the demand rule in Players in the chain).
11. Worker price: (W + R) / 2, set at the start of each game day, fixed for that day. Only town workers get it.

Result: a player pays about C x 1.44 for a raw good. A made good costs more because each maker adds labour and 20%.

Rules:

- The town recalculates the wages at the start of each 7-day week, from the meal prices on that day. When food gets dearer, wages go up.
- To make the shops use the chain, set the item value of each town good to its W. The shop then charges W x the shop markup.
- The shop markup is 1.3 now. Dave's chain uses 1.2 (Dave, Q5: 1.2).

Assumption: M x 1.67 and M x 1.4 for the manager and the planner are this thread's picks.

## Worked example: one work day

A town with Tom, Pax, 3 loggers and 3 miners costs 182 a work day and earns 219 at wholesale. That is a 20% margin. Workers use basic meals and stone tools (The anchor price). The outputs a worker-day are assumptions. Town plan stages 4 and 5 must measure them.

### Cost of a worker-day

| Line | Logger | Miner |
| --- | --- | --- |
| Wage (M x 1.2, M = 16) | 20 | 20 |
| Tool wear: Stone - Axe retail 14 lasts 4.5 days (900 uses, 200 blows a day) | 3.1 | - |
| Tool wear: Stone - Pickaxe retail 14 lasts 15 days (4,500 uses, 300 blows a day) | - | 0.9 |
| Overhead: (Tom 27 + Pax 23) / 6 workers | 8.3 | 8.3 |
| Cost of a worker-day (D) | 31.4 | 29.3 |

### Price of each good

| Good | Units a worker-day (assumed) | C | W (C x 1.2) | R (W x 1.2) | Value now |
| --- | --- | --- | --- | --- | --- |
| Softwood log (spruce, pine, birch, plain Log) | 12 | 2.6 | 3.1 | 3.8 | 4 to 32 |
| Hardwood log (oak, beech, maple, walnut, mahogany): x 1.3 for weight | 12 | 3.4 | 4.1 | 4.9 | 48 |
| Ore (copper, tin, iron) | 11 | 2.4 | 2.9 | 3.4 | 5 to 6 |
| Flint | 10 | 0.29 | 0.35 | 0.42 | 2 |
| Stone | about 100 | by-product | 1 for 60 | 2 for 60 | 1 for 60 |

How the miner numbers are made: two trips a day with a 35 kg load, about 50 kg stone, 17 kg ore and 3 kg flint. Ore pays 90% of the day and flint 10%. Stone is a by-product: the town uses what it needs and sells the rest at the lot price (Q3). Three miners bring in about 5 copper of stone a day, so the margin stays about 20%.

Result: the plain Log value (4) already fits the chain. Species logs (24 to 48) are 8 to 12 times too high (F4). Ore drops by half.

### Town day budget

| Line | Copper a work day |
| --- | --- |
| Wages: 6 workers x 20, Tom 27, Pax 23 | -170 |
| Tools | -12 |
| Sales: 36 logs x 3.1 | +113 |
| Sales: 33 ore x 2.9 | +95 |
| Sales: 30 flint x 0.35 | +11 |
| Margin | +37 (20%) |

Each worker has 2 days off in each week, with no wage on those days. The days off are staggered (R-NPC-TOWN-DAYS-OFF), so about 2 in 7 workers are off each day and the town sells every day. A week is still about 5 x 37 = 185 margin, because the wages and the output both fall to 5 of 7.

### Start funds

The start funds pay 6 days of wages for the crew hired before the first log sale (coordinator 22 Dec 2026, `start_funds` in town.json): manager, planner, the Store Master (keeper), 3 workers, 3 miners and `guards.min` guards, x `pay_margin` 1.3 for the output pay: (27 + 23 + 30 + 60 + 60 + 60) x 1.3 x 6 = 2028. Until the first yard sale, Tom's buys keep back the pay days left of the 6, x 1.3 (`_buy_reserve`).

For comparison, with the current log values the 36 logs alone give the town 432 to 864 a day.

## Vendor coins

Vendors buy town goods to replace what they sell, so player demand sets the town income. The town day budget needs 234 a day from vendors. All vendors together refill only 640 a day, and players sell into the same purses (F5).

### Floor rule (Dave, town plan)

1. Each vendor has a floor. Recommended floor: the current purse cap (Hob 300, Edda 150, Skritch 120, the others 200).
2. Below the floor, the vendor refills at the current refill rate (Hob 100, Edda 50, Skritch 40, the others 70 a game day).
3. Above the floor, the vendor keeps all coins. There is no cap.
4. The coins go down only when the vendor buys from players, from the town or from a town shop.

### Where vendor coins come from

The town wages come back to the vendors. In the worked example 6 workers pay for meals 6 x 16 = 96 a day. Tools and pocket money go to other vendors. These coins are above the floor, so the vendors can spend them on town goods.

### Vendor buy limit for town goods

1. A vendor buys only the item kinds in his shops.json `buys` list. The town sale ignores this list now.
2. A vendor buys a town good only when it is on his shelf list, or it is an input for a good he makes (Town processing).
3. Daily amount: the units of that good he sold yesterday, plus the free shelf space. A vendor does not buy goods he cannot sell.
4. Budget: the coins above his floor, plus half of his daily refill. He always keeps the rest of the floor for players.
5. The manager sells first to the vendor with the largest budget for that good, then to the next.
6. Goods that no vendor buys stay in the work yard. The town plan balance rule then moves workers to the goods that sell.

### Shelves

1. A vendor shelf refills first from the goods he bought.
2. When he has no bought goods, it refills from nothing at the current rate, so the game still works with no town.
3. Later: when a town supplies a good all the time, the refill from nothing for that good stops.
4. Town shops (NPC same rules item 9, 24 Dec 2026): steps 1 and 2 are for the travelling vendors only (R-TRADE-SHELF-MIN). The shelf of a vendor who moved into a town, and every inn row, never refills from nothing. The shopkeeper fills it in person: town-made goods (the innkeeper's cooking), yard goods above `trades.shelf_keep` carried from the yard, or goods the town lacks bought at an outside seller's stall with the shop's purse (`src/stream/town_restock.gd`). A row nobody in reach sells stays empty.

Assumption: half of the daily refill (step 4) is this thread's pick.

## Town processing

The town economy grows in three phases. Each phase removes one 20% markup from the tools the workers use.

| Phase | Who makes tools and sawn wood | Price a town worker's tool costs the town | Starts when |
| --- | --- | --- | --- |
| 1. Vendors | Vendors make goods from the raw goods they buy at W | R: inputs at W, plus vendor labour, plus 20% | Now (after town plan stage 5) |
| 2. Town shops | A shop owner in a town building buys raw goods from the town at W | Worker price: (W + R) / 2 | The town has built the shop |
| 3. Town works | A town-paid worker makes goods in a town-owned building | C: inputs at C, plus the worker wage. No markup | The town has built the works |

### Town works (phase 3)

| Works | Worker | Inputs | Outputs | Buyers |
| --- | --- | --- | --- | --- |
| Charcoal kiln | Burner | Logs, firewood | Charcoal | Smelter |
| Smelter | Smelter hand | Ore, charcoal | Copper, tin, bronze and iron ingots | Smithy, vendors |
| Smithy | Smith | Ingots, sticks | Axes, pickaxes, hoes, nails, hinges | Town workers, players, vendors |
| Log mill (saw mill) | Sawyer | Logs | Lumber, hardwood boards | Town builders, players, vendors |
| Mason yard | Mason | Stone | Cut stone blocks | Town builders, players |

Rules:

1. A works worker gets the skilled wage: M x 1.67 (60 now).
2. Inside the town, goods move at C. The town makes no profit from its own works.
3. The town gives each worker the tools from its own works first. It buys from vendors only when its works have none.
4. Surplus goods go on sale at the works: to players at the market retail price, to vendors at W.
5. The mason yard uses town stone. Cut stone blocks are the main stone sale good. The town also sells raw stone by the lot (Q3).

### What the town sells (Dave, 19 Dec 2026)

"In the beginning, they sell anything to make money. Until they can afford to set up their own Blacksmith and sawmill. After that, they don't have to sell stuff off anymore. But they [should still sell] a little bit like 10% or 20% for the sake of the economy."

1. Before the town has its own blacksmith (smithy) and sawmill (log mill): the town sells all the raw goods it brings in to the vendors. These sales pay the wages.
2. After the town has both: the town keeps most raw goods for its own works and builds. It still sells 10% to 20% of each raw good to the vendors, so the vendors and the players get goods.
3. The manager sets the share once a game month from the town's needs (Dave, 19 Dec 2026, 21:53Z): 20% when the funds hold 7 days of wages or less, 10% when they hold 30 days or more (town.json `works_sell`).

### Example: one Copper - Axe

The recipe is 2 copper ingots and 1 stick at a forge.

| Phase | Inputs | Skill fee | Markup | Price |
| --- | --- | --- | --- | --- |
| 1. Vendor | 2 copper ingots at W 13.7 = 27.5 | 5 + 10% of inputs | x 1.2 (W 42), then x 1.2 retail | 51 |
| 2. Town shop (worker price) | Same | Same | (W + R) / 2 | 47 |
| 3. Town works | 2 copper ingots at C 11.4 = 22.9 | 5 + 10% of inputs | none | 30 |
| Now | - | - | value 40 x 1.3 | 52 |

Assumption: 2 ore for each copper ingot. The current smelter ratio is not verified (Audit findings).

## Money in and out of the world

New coins come only from vendor refills below the floor, goal and job rewards, and town start funds. The town loop itself makes no new coins: it moves coins from vendors to the town, to the workers, and back to the vendors.

| Flow | From | To | Type |
| --- | --- | --- | --- |
| Vendor refill below the floor (640 a day at most for the 9 town vendors) | None | Vendors | Faucet |
| Goal, job and bounty rewards | None | Players | Faucet |
| Town start funds (admin now, a founding player later) | None or the founder | Town | Faucet now |
| Wages | Town | Workers | Transfer |
| Meals, pocket money | Workers | Vendors | Transfer |
| Tools for workers | Town | Vendors or town shops | Transfer |
| Goods sales | Vendors | Town | Transfer |
| Player purchases | Players | Vendors | Transfer |
| Player sales | Vendors | Players | Transfer |
| Repairs at a smith | Players | Vendors | Transfer |

There is no sink now. With the floor rule, vendor savings can grow with no limit (Dave, Q4: no limit first; add upkeep only if the ledger shows coins piling up).

### Tom's ledger

The manager records each game day in the town log:

- Wages paid, tools bought, goods sold (good, units, buyer, price).
- Units each worker brought in, by good.
- C, W and R for each good, from the last 7 days.

The ledger replaces the assumed outputs in the worked example with measured ones. The admin reads it on the town hall.

### Balance checks

A data check (like test_economy_guard) runs on each change to prices or town settings:

1. Wage is M x 1.2 or more.
2. For each good the town sells: W is C or more.
3. Shop sell price is more than shop buy price for the same good (the current guard).
4. Town margin over the last 7 days is between 10% and 30%. Outside this range the ledger marks it for the admin.
5. Vendor savings above the floor: the ledger shows the 7-day change for each vendor.

## Players in the chain

Players buy at the market retail price and sell to vendors as walk-in sellers. Later they can also sell to the town at cost price.

| Action | Price now | Price in this plan |
| --- | --- | --- |
| Player buys from a vendor | value x 1.3 x shelf factor | W x 1.2 x shelf factor x market factor |
| Player sells to a vendor | value x 0.55, minus 3% for each unit sold | No change (value = W, so 0.55 x W) |
| Player buys from a town shop or works | Not built | Market retail price |
| Player brings raw goods to the town yard (later, a paid job) | Not built | C for each unit. The player earns what a town worker earns |
| Town worker buys from a player sales stand | Not built | The stand price, when it is the lowest for that tier |

### Market factor (Dave: "how much people are willing to pay and how much demand there is")

The market factor is a second price move on top of the shelf factor. It changes once each game day for each good at each seller.

1. Compare the units sold yesterday with the units restocked yesterday.
2. Sold more than restocked: the factor goes up 5%. Maximum 1.5.
3. Sold less than half of the restock: the factor goes down 5%. Minimum: the price stays above W.
4. Else: no change.

Result: a good that players buy a lot gets dearer, and a good nobody buys gets cheaper, but never below the wholesale price.

Assumptions: 5% a day and the 1.5 maximum are this thread's picks.

Effect on player income: with log values from the chain, a player gets about 2 for each log (13 to 26 now). Picking and crafting income does not change.

## Price catalogue

Every item in the catalogue now has three prices: wholesale, town pays and retail. All follow from the anchor price. The full list is the workbook [town_economy/price_catalogue.xlsx](town_economy/price_catalogue.xlsx). It covers 1,410 items, 58 tame animals and 32 extra goods and services. 41 items have no price: water, rotten food, ground marks and placed trap states.

| Price | Who pays it | Formula |
| --- | --- | --- |
| Wholesale (W) | Vendors and town shops, to the town | Anchor x the item's ratio (pattern below) |
| Town pays (T) | The town, to a worker, a player or a supplier | W / 1.2 (the cost price) |
| Retail (R) | Players, to a vendor or a town shop | W x 1.2, then supply and demand |

### The pattern

1. Gathered goods (berries, fruit, nuts, herbs, fish, sticks, fibre, stone): the picking value, from Dave's first-day rule. This is the work of one person in the woods, at the anchor wage.
2. Logs, ore and flint: the town labour chain (Worked example).
3. Ingots (assumption): copper or tin = 2 ore; bronze = 3 copper + 1 tin ingots, divided by 4; iron = 3 iron ore; steel = 1 iron ingot. Charcoal and the forge fee added.
4. Each made good: (inputs + skill fee) x 1.2. When an item has more than one recipe, or can also be gathered, the cheapest way sets the price.
5. Structures with no recipe: blueprint materials x 1.2.

| Where it is made | Skill fee for one craft |
| --- | --- |
| By hand | 2.5 + 10% of inputs |
| Cooking stations | 2.5 |
| Workshop tables (workbench, tailor, leather, loom, saw mill and others) | 2.5 |
| Forge (copper, bronze) | 5 + 10% of inputs |
| Brick forge (iron, steel) | 10 + 25% of inputs |

The fees are fitted to the current values, so most items move little. A fee for a batch (100 nails) is shared by all items of the batch. Goods under 5 copper go in lots of 5 copper or more, so the 20% steps work in whole coins.

Result: 108 items move more than 2 times. The workbook marks them. Examples: species logs 32 to 3, gambeson 70 to 15, steel anvil 160 to 393, wool cloak 65 to 133. Tool ladders keep their sequence: Stone - Axe 11, copper 42, bronze 58, iron 88, steel 163.

1,271 priced items have no vendor that sells them now. Examples: all hoes, bronze and iron tools, nails, hinges, building kits, most seeds.

### Tame and live animals

The price goes up with size, taming days, care cost and rarity.

`W = (anchor / 6) x 10 x min(health, 150) x (1 + taming days / 10) x exotic x care x use`

Exotic: 1.5 for warm climates, 3 for fantasy creatures. Care: 1.25 for a meat or fish eater. Use: 1.5 for a working or produce animal (horse, donkey, cow, sheep, goat, dog, cat, poultry, camel, elephant). A live caught animal that is not tame is half the tame price. Rounded to 5.

| Animal | Taming days | Tame W | Live caught W |
| --- | --- | --- | --- |
| Chicken | 1 | 50 | 25 |
| Rabbit | 4 | 70 | 35 |
| Pheasant | 2 | 70 | 35 |
| Goose | 1 | 165 | 80 |
| Sheep | 6 | 530 | 265 |
| Goat | 6 | 600 | 300 |
| Dog | 3 | 610 | 305 |
| Donkey | 5 | 1,010 | 505 |
| Horse | 8 | 1,620 | 810 |
| Cow | 4 | 1,680 | 840 |
| Brown bear | 30 | 6,000 | 3,000 |
| Unicorn | 20 | 5,400 | 2,700 |
| Tiger | 40 | 11,250 | 5,625 |

The live chicken, rabbit, pheasant and grouse items are worth 25 now. The formula gives 25 to 35 for a caught one. The workbook lists all 58 kinds.

### Extra goods and services players may want

The game has no price for these, or no vendor offers them. The workbook gives each a first price.

- Carts, wagons, sleighs and carriages (future items): cart 400, farm wagon 900, covered wagon 1,400, traveller's wagon 2,500.
- Saddle and bridle 120, animal feed (10 kg grain) 6, saplings 8, seeds of every garden crop, building kits, nails and hinges by the box.
- Copies of saved building plans 20 and bark maps 15.
- Inn bed 5 a night and inn meals (no inn yet).
- Hire a town worker for a day 41, a wagon and driver 15 a trip, stabling 3 a day, horse shoeing 50.
- Warehouse crate rent 5 a week, a town plot 10 x 10 m 500 (or 20 a week), a market stall 30 a week, a ferry crossing 2.

Assumptions: the extra goods prices, the animal formula factors and 0.05 copper a craft second are this thread's picks.

## Changes and town plan stages

Each change goes into a stage that the town plan already has. No new stage is added. No change starts before Dave approves the town plan and this plan. All code work is paused now.

| No. | Change | Files | Town plan stage |
| --- | --- | --- | --- |
| E1 | Town sale: use the sale lot, the vendor buys list and W. Fixes F2 and F3. | server_trade.gd `town_sell`, server_town.gd `_sell` | 4 |
| E2 | Re-price the wood ladder from the chain: logs, lumber, boards, firewood (after Q1). Fixes F4 and F9. | items.json, shops.json `buy_rules` | 4 |
| E3 | Tom's ledger in the town log: costs, sales, units for each worker. | server_town.gd, town.json save | 4 |
| E4 | Balance checks 1 to 3 as a data check. | tools, test_economy_guard | 4 |
| E5 | Check the smelter ore to ingot ratio against ore value. | structures.json `smelt` | Before 5 |
| E6 | Vendor floor rule. Fixes F6. | server_trade.gd `_refresh`, purse adds | 5 |
| E7 | Vendor buy limit for town goods. Shelves refill first from bought goods. Fixes F5. | server_trade.gd, shops.json | 5 |
| E8 | The town sells raw stone by the lot of 60 and keeps what its roads and buildings need (Dave, Q3). Fixes F8. | server_town.gd | 5 |
| E9 | Wage formula from meal prices, weekly. Tom M x 1.67, Pax M x 1.4. Start funds 730. Fixes F1. | town.json, server_town.gd | 6 |
| E10 | Tool wear and overhead in C. Balance checks 4 and 5. | server_town.gd | 6 |
| E11 | Shop markup 1.2 (after Q5) and the market factor. | coins.json, trade_prices.gd | After 6 |
| E12 | Vendors make goods from bought inputs (phase 1). Fixes F7. | server_trade.gd, shops.json | After 7 |
| E13 | Town shops (phase 2), then town works (phase 3). | New | After 7 |

This plan answers town plan question 6 (vendor floor): keep the current purse caps as the floors.

### Built (19 Dec 2026, after Dave's Q1 and Q5)

- E2 and the catalogue: items.json `value` is the wholesale price W of one lot, from the price workbook (459 items). Hob's Plank and Hardwood board rules keep only the daily limit; the price comes from items.json.
- E11: shop markup 1.2 (coins.json `sell_markup`).
- Town sale price: the town gets W (coins.json `sell_share` 1.0). A player still gets 0.55 of W.
- E7 (first part): a vendor buys town goods only of the kinds in his `buys` list, and spends on them only the coin above his floor plus half his daily refill a game day (`town_budget`, coins.json `town_refill_share`). The shelf and "sold yesterday" limits wait for E12 (vendors make goods), so the town can still sell logs and ore now.
- Not changed, with the reason:
  - Structures (398) keep no value: they are placed, not traded.
  - Ingredient groups (11) keep their values: they are never items in a pack.
  - Logs, ores, Plank, Wooden block, Wooden pin, Wooden shingle, Rope and the Candle keep a lot of 1 (value rounded: log 3, ore 3, Plank 2, Wooden block 1; Rope 15, more than the 4 twine in it; the rope goods follow it: Shore net 62, Good fish trap 60, Quality fish trap 92, Rope net 111, Logging bridle 58). Assumption: one log or ore must sell alone, and the economy guard reads a lot output as single items.
  - 10 items keep their current value because the economy guard (test_economy_guard) holds them: rivets, the roasted nuts, roasted morels, roasted fiddleheads, brick, sling stone and dried mushrooms.

## Questions for Dave

| No. | Question | Recommendation |
| --- | --- | --- |
| Q1 | Logs: set log values from the labour cost (about 3 to 4 wholesale, a player gets about 2), or keep the species values (24 to 48)? | Labour cost. Dave: yes (19 Dec). |
| Q2 | Player sales: keep 0.55 of the value at vendors, and later let the town buy raw goods from players at cost price as a paid job? | Yes. Dave: yes (19 Dec). |
| Q3 | Stone: the town keeps all stone for its roads and buildings, and sells only cut stone blocks later? | Yes. Dave: no (19 Dec). The town also sells raw stone, by the lot of 60. |
| Q4 | Vendor savings above the floor: no limit, or a small daily upkeep (for example 5% of the savings) so coins leave the world? | No limit first. Add upkeep only if the ledger shows coins piling up. Dave: yes (19 Dec). |
| Q5 | Shop markup: your 20% (1.2), or keep the current 30% (1.3)? | 1.2, to match your chain. Dave: 1.2 (19 Dec). |
| Q6 | Wages from the tuned meal price (16): worker 20, Tom 27, Pax 23 (now 20, 40, 30)? | Yes. Dave: yes (19 Dec). |
| Q7 | Town smithy and log mill: a town-paid worker who makes tools at cost for the town (phase 3), after shop owners who buy at wholesale (phase 2)? | Yes, in that sequence. Dave: yes (19 Dec). |

| No. | Question | Recommendation |
| --- | --- | --- |
| Q8 | Fit all prices to one pattern from one anchor price? Dave: yes (19 Dec). Done in the workbook. | Yes. |
| Q9 | Tame animal formula: size, taming days, exotic, care and use. Is a horse at 1,620 and a tame chicken at 50 right? Dave: yes (19 Dec). | Yes, tune the factors after play. |

## Sources

All from DSul3791/DynastyALWL, branch NPCs_Useful_Branch at b461c8f4 (19 Dec 2026).

- data/items/coins.json: trade markups, demand, stock and purse defaults.
- data/npcs/shops.json: vendor stock, buys lists, purses, buy rules.
- data/items/items.json: item values, sale lots, tool durability.
- data/items/weights.json: item weights.
- data/items/drops.json: tool wear for each use.
- data/items/recipes.json, data/items/structures.json: tool recipes, saw mill, smelters.
- data/npcs/town.json, src/stream/server_town.gd: town wages, funds, daily sale.
- src/stream/server_trade.gd, src/shared/trade_prices.gd: town sale, purse refill, prices.
- docs/ECONOMY_FIRST_DAY.md, docs/mirror/items/COINS.md: income targets and price anchors.
- [Town planner and worker system: design plan](TOWN_WORK_SYSTEM.md).
