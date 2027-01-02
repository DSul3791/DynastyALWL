# Meshy credit ledger
**Status: IN FORCE** (`MESHY_PIPELINE.md`). One line per Meshy job, newest last. Actual = the task's `consumed_credits` (failed jobs are refunded: write 0 and "failed").

## Month
| Month | Plan credits | Balance at start | Approved budget | Spent | Left of budget |
| --- | --- | --- | --- | --- | --- |
| 2026-12 | 8,000 a month (Ultra) | 14,200 (get_balance, 3 Dec 2026 9:28 PM Halifax; the split between monthly and permanent credits is not reported) | 175 (starter tools, group 1) | 147 | 28 |

Prices from get_balance the same day (credits): geometry 20 (meshy-7.1, meshy-6), 5 (meshy-6-lite, meshy-t2, meshy-t2.5); 2k/4k geometry pass +5; texture 10 (15 at 8k); image_to_3d 30, untextured 20; text_to_3d preview 20, refine 10; text_to_image 9; image_to_image 12. Not reported: rig, animate, remesh, multi-image (estimate from the skill's price list).

## Approvals
| Date | Dave's words (message id) | Covers | Credits |
| --- | --- | --- | --- |
| 2026-12-04 | Pressed "Test with the starter tools" on the card "Which models should I start making first?" (cmsg_01CXrz1MQazDDtx9aw4upYFp41QBPtzXw6b9SvmqVjruDy) | Group 1: stone axe, stone pickaxe, stone knife, stone hammer, wooden shovel, wooden hoe, torch | about 175 |
| 2027-01-01 | "yes please try to make the models" (cmsg_01CXrz1MQazDDtx9aw4upYFp6hY4E1bkoT4RV2EgbEbajk), answer to the coordinator's ask to remake two models (one-time exception to R-ASSET-NO-REMAKE) | Nettle tea (not remade: model already right) and Boiled fiddleheads | not set |

## Jobs
| Date | Asset | Task id | Job | Estimate | Actual | Result (kept, failed, redo) | Approval | Balance after |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-12-04 | stone_axe | 01a23eb5-1a89-770c-b611-26c548340aef | text preview t2.5 | 5 | 5 | kept | card above | |
| 2026-12-04 | stone_pickaxe | 01a23eb5-895a-744a-bbf6-531bd548186a | text preview t2.5 | 5 | 5 | wrong shape (paddle), redo | card above | |
| 2026-12-04 | stone_knife | 01a23eb5-9241-70db-b7ac-ca903283d3f3 | text preview t2.5 | 5 | 5 | kept | card above | |
| 2026-12-04 | stone_hammer | 01a23eb5-9963-77b9-ad84-034d49f35beb | text preview t2.5 | 5 | 5 | kept (fixed in Blender) | card above | |
| 2026-12-04 | wooden_shovel | 01a23eb5-a283-74c0-9d76-7f29a1050d01 | text preview t2.5 | 5 | 5 | kept | card above | |
| 2026-12-04 | wooden_hoe | 01a23eb5-acbd-743a-8073-7a8e70ea7978 | text preview t2.5 | 5 | 5 | wrong shape (spade), redo | card above | |
| 2026-12-04 | torch | 01a23eb5-b715-76f2-8ae8-0df1329f6dac | text preview t2.5 | 5 | 5 | wrong shape (broom), redo | card above | |
| 2026-12-04 | stone_pickaxe | 01a23ee4-12f2-73f7-9fca-f7a375dacae6 | redo text preview | 5 | 5 | blunt mallet, not used | card above | |
| 2026-12-04 | wooden_hoe | 01a23ee4-1b9d-7329-abd1-196f6b458ea6 | redo text preview | 5 | 5 | pitchfork, not used | card above | |
| 2026-12-04 | torch | 01a23ee4-255c-70be-b2a3-ac37fea6c2c2 | redo text preview | 5 | 5 | thin staff, not used | card above | |
| 2026-12-04 | stone_axe | 01a23ee4-2d22-70e1-84c5-5aa3832e705f | refine meshy-7 PBR | 10 | 10 | kept | card above | |
| 2026-12-04 | stone_knife | 01a23ee4-350c-76db-900f-0eea5d162d58 | refine meshy-7 PBR | 10 | 10 | kept | card above | |
| 2026-12-04 | stone_hammer | 01a23ee4-3d57-73c6-b20d-2100ef656169 | refine meshy-7 PBR | 10 | 10 | kept | card above | |
| 2026-12-04 | wooden_shovel | 01a23ee4-467a-7635-98aa-daf9dc4b5694 | refine meshy-7 PBR | 10 | 10 | kept | card above | |
| 2026-12-04 | stone_pickaxe | 01a23ee5-5c5f-75b8-be4e-463a5b139eb6 | text_to_image nano-banana-2-1 | 4 | 4 | kept | card above | |
| 2026-12-04 | wooden_hoe | 01a23ee5-63bc-7289-8153-f68520132d40 | text_to_image nano-banana-2-1 | 4 | 4 | kept | card above | |
| 2026-12-04 | torch | 01a23ee5-69d4-773e-8499-91ee4b24b814 | text_to_image nano-banana-2-1 | 4 | 4 | kept | card above | |
| 2026-12-04 | stone_pickaxe | 01a23ee6-f0a0-752f-98db-f5e7e19ad92f | image_to_3d t2.5 + meshy-7 | 15 | 15 | kept | card above | |
| 2026-12-04 | wooden_hoe | 01a23ee6-fd49-776c-a9b6-6acf9777c075 | image_to_3d t2.5 + meshy-7 | 15 | 15 | kept | card above | |
| 2026-12-04 | torch | 01a23ee7-0895-724b-9f77-c3840964bfeb | image_to_3d t2.5 + meshy-7 | 15 | 15 | kept | card above | 14,053 |
| 2027-01-01 | fiddleheads_roasted | 01a2d203-76e1-710d-b55c-4b6044d2740b | text preview latest (reference) | 20 | 20 | deep bowl hid the coils, not used | 1 Jan above | |
| 2027-01-01 | fiddleheads_roasted | 01a2d204-6e12-7048-baa8-d2210922bf34 | text preview latest (reference) | 20 | 20 | kept as reference | 1 Jan above | |
| 2027-01-01 | fiddleheads_roasted | 01a2d205-f815-7431-bb6d-c2b278f1fafd | text refine meshy-7 PBR (reference picture) | 10 | 10 | kept as reference | 1 Jan above | |
| 2027-01-01 | fiddleheads_roasted | 01a2d209-94e0-72ec-b3a2-a3bf7027f3f8 | image_to_3d t2.5 3000 + meshy-7 | 15 | 15 | kept (PR #3240) | 1 Jan above | 9,735 (9,800 before) |

Starter tools: balance 14,200 before, 14,053 after (get_balance 4 Dec 2026 01:38 and 02:37 UTC); the per-job actuals come from the price list and their sum matches the 147 drop exactly. No failed jobs. Dave approved the results 4 Dec 03:18 UTC: "they all look great. put them in".
