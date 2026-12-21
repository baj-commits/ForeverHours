# Progress on ForeverHours 2.0

A new session can continue from this file alone. The full brief is summarised at the bottom.

**Branch:** `release/2.0` (from 1.2.3 on `main`). Nothing is pushed, merged or published until Baj says so.

## Where things are
| Stage | Release | State |
|---|---|---|
| 1 | 1.3.0: audit, fixes, speed, minimap icon | done, reviewed, waiting for in-game checks |
| 2 | 2.0.0-beta: theme, Shopping, Selling, Cancelling and ForeverHours tabs, tooltips, warnings | done, reviewed, waiting for in-game checks |
| 3 | 2.0.0: crafting, "what should I do right now?", polish | done, reviewed, waiting for in-game checks |

## How the code is laid out
`ForeverHours/` in load order (see the .toc):
- **Pure Lua, tested without the game:** `Jobs.lua` (work in small slices, pausable sort), `Price.lua` (the only undercut and deposit rules), `History.lua` (saved prices, statistics), `Advice.lua` (deals, bags, farming, flips), `Theme.lua` (every colour, size and spacing), `Lists.lua` (shopping lists, import and export, CSV), `Checks.lua` (warnings, buy verdicts, cancel advice), `Craft.lua` (crafting cost and profit, the Crafting list, what goes on the "Right now" screen).
- **Game side:** `Core.lua` (settings, which auction house, store, change counters, background lists, saved-data upgrades), `Items.lua` (item keys, random suffixes, deposits, bags), `Market.lua` (deals, browsing, item searches, own auctions), `Scan.lua`, `Sniper.lua`, `Requests.lua` (the one queue for everything our tabs ask the server), `Shop.lua` (lists, searching, buying), `Sell.lua`, `Cancel.lua`, `Recipes.lua` (recipes you know, vendor prices, what a reagent costs), `Events.lua` (last).
- **`UI/`:** `Format`, `Controls` (every control), `Native` (Blizzard's look for those controls), `Detail` (price chart and hours), `Rows`, `Window` (our own window), `Tooltip`, `SellHelper`, `Minimap`, `Slash`, `AHWindow` (our tabs and pages inside Blizzard's window), `ShopTab`, `SellTab`, `CancelTab`, `HomeTab`, `CraftPanel` (under Blizzard's crafting window).

Two looks: our own window is dark with cyan; everything inside Blizzard's auction house window looks like Blizzard's. A frame with `.native = true` hands that down to every `K.` control made inside it (use `K.New` for plain frames in between). Colours then come from `Theme.blizzard`. On those pages show money with `ns.Coins`, elsewhere with `ns.Money`.

Our auction house pages cover Blizzard's page and never hide or change it. They sit above its content (highest at frame level 350) and under its portrait (400) and border (500). Never call `AuctionHouseFrame:SetDisplayMode` from our code: that makes the game block using items from the bags while the auction house is open.

Other addons' tabs: `UI/AHWindow.lua` looks at every button hanging under the window, whoever made it, and puts ours after the last one. It looks again a few times in the first 3 seconds, because some addons add theirs late. Don't add checks for addons by name. A page of ours lies over whatever was open, and closes when any other tab is clicked.

Our tab buttons need a parent of their own, because their template adds itself to its parent's `Tabs`. Nothing of ours may open by itself with the auction house unless the player switched it on (`tests/test_native.lua`).

Rules of the code:
- Long loops go in `ns.Job(name, fn)` and call `pause()`. Never pause inside `pcall`, a sort comparison, or a `pairs()` loop over a shared table.
- After changing data call `ns.Changed("prices" | "scan" | "deals" | "bags" | "mine" | "watch" | "settings" | "house")`. `DEPENDS` in `UI/Window.lua` says which tab cares.
- `ns.On(name, fn)` / `ns.Emit(name, ...)`: "changed", "scan", "listings" (fresh listings of an item), "bought", "posted", "pick".
- Our tabs never call restricted functions except in `ns.AskPrice`, `ns.ConfirmBuy`, `ns.Post`, `ns.ConfirmPost` and `ns.CancelOne`, each straight from a button.
- Stars live in `ForeverHoursDB.watch`; `ForeverHoursDB.lists[1]` is the starred list and only stores its name searches.
- Every price suggestion goes through `ns.Undercut` / `ns.PostPrice` with `ctx`.
- Statistics cost about a millisecond per item the first time. Call `ns.Warm(ids)` before drawing many: it works them out in the background and sends "warm" when done.
- Vendor prices are only ever learned from vendors (`ForeverHoursDB.vendorBuy`, copper each). There was a built-in list; public sources don't say whether their prices are per piece or per stack, so it was dropped.
- Crafting costs (`ns.CraftCost`) keep a tally of units already used, so a listing is never counted twice, and price whole crafts. `ns.BuyPrice` says how it got a price; anything but "ah" and "vendor" is an estimate.
- The answer to a name search doesn't say which search it's for, so `Requests.lua` sends the next one only after the last is answered (`opts.browse`), the sniper's included.
- An item with nothing in the last 14 days keeps a "nothing there" result in `Store.stats`. Without it, background work repeats for ever.
- Recipes are saved with the character's skill line (`recipe.c`). Those of a dropped profession stay saved but don't count.
- Item keys: `itemID`, `"itemID:suffix"`, or `"itemID:b<bonus>"` until the suffix is learned (see `Items.lua`).

## Testing
- `lua tests/run.lua ForeverHours/` runs everything (Lua 5.1 to 5.4). Add `1/4` to `4/4` to run it in parts side by side. Without Lua: `pip install lupa`, then `python tests/runlua.py 5.1 tests/run.lua ForeverHours/`.
- `lua tests/perf.lua ForeverHours/` measures work per frame. `luacheck ForeverHours tests` must be clean.
- `tests/mock.lua` is a mock game client. It checks every `C_AuctionHouse` call and event name against `tests/forever_api.lua`, and every Blizzard template and picture we use, which `tests/gen_api.py` makes from Blizzard's interface code (github.com/Gethe/wow-ui-source, branch `forever`). It blocks restricted calls outside a click and records more than one per click.
- `python tests/render.py tests/scene.lua <out folder>` draws every screen with made-up data (`tests/demo.lua`). Blizzard's art is drawn as simple look-alikes. `tests/test_layout.lua` checks the same screens for cut-off or overlapping text. Use `K.Fit` for lines that may get long.
- `tests/fixture_1_2_3.lua` is saved data made by the real 1.2.3.

## Things learned about Forever
- The answer to "what does this cost?" (`COMMODITY_PRICE_UPDATED`) doesn't say which item or how many it's for, so `Shop.lua` never has two questions open at once.
- Posting several pieces of gear makes one auction after another, with `AUCTION_MULTISELL_UPDATE` and `_FAILURE` events. `Sell.lua` counts them.
- Nothing may be posted, bought or cancelled while `IsThrottledMessageSystemReady()` is false (`ns.CanSend`).
- Links carry a random suffix as a bonus ID; the auction house's item keys use a different number. Nothing in the API translates one to the other, so pairs are learned when both are visible.
- `SupportsCopperValues()` can be false: then only whole silver is accepted.
- Bags 0 to 5 hold sellable items; 5 is the reagent bag.
- Crafting is `Blizzard_Professions` with a `Camelot` override.
- Restricted calls (post, cancel, bid, start commodity purchase) work from ordinary addon code as long as they come directly from a click.

## The release zip
`git archive --format=zip -o ForeverHours-<version>.zip HEAD ForeverHours` gives a zip with only the `ForeverHours/` folder. Zips aren't committed.

## The brief, in short
The owner is Baj. The addon is for WoW Forever 1.60.1 (interface 16001): vanilla content on the modern client, so modern `C_AuctionHouse` calls.

**Stage 1 (1.3.0):** audit and test the maths, fix the nine suspected bugs, keep any frame under about 5 ms with 50,000 listings and 10,000 items, no memory growth, minimap icon centred.

**Stage 2 (2.0.0-beta):**
- `Theme.lua` holds every colour, font size and spacing; no raw colours elsewhere. Dark theme: window `#0e1116`, panel `#151a21`, hover `#1c232c`, border `#2a3441`, text `#e6edf3`, muted `#8a93a3`, cyan `#4fc3f7` used sparingly; blue = cheap, orange = pricey. Contrast 4.5 or more, 1-pixel borders at any UI scale, nothing clipped. Covers every surface.
- Tabs added to Blizzard's auction house window; Blizzard's own tabs keep working.
  - **Shopping:** name search with exact match; filters for category, quality, required level, item level, price. Lists: create, rename, reorder, delete, search a whole list with one click, import and export as text, results as CSV. Results show price, quantity, compared with normal, good time to buy or not. Click for price history and the best-hours bar. Starred items become the default list.
  - **Selling:** sellable bag items, filter, hide items. Current listings, price history, suggested price with the reason, quantity, duration, deposit, fee, what you keep, how long to sell. Undercut by percentage, fixed amount, or match. Optionally pick the next item after posting.
  - **Cancelling:** your auctions, which are undercut and by how much, cancel cost. Undercut scan one by one. **Cancel next** cancels one per click. Say when leaving it up is better.
  - **ForeverHours:** full scan with progress and cooldown, optional scan on opening (off by default), last scan, how much data, settings page.
- All tabs: right-click a header to choose columns, click to sort, both remembered.
- Tooltips: price and its age, vendor price, best hours, stack total with Shift. Disenchant value only with reliable Forever data.
- Warnings that need a second click: below vendor, far below normal, missing or extra digit, buying far above normal.

**Stage 3 (2.0.0):** a Search button for a recipe's reagents when crafting and auction windows are both open; crafting cost, sale price and profit after fees (vendor reagents at vendor price, missing prices said out loud). A Crafting view with the most profitable recipes seen. The first screen answers "what should I do right now?" with the best few things to farm, buy, sell or craft, and why. Keep Deals, Shopping list, My Bags, Farming, Help, Flip.

**Rules:** one click, one action (every buy, bid, post, cancel from its own click). Respect the throttle and scan cooldown; automatic searching only for the sniper and searches the player started. No taint: hook safely, never replace Blizzard functions. Nothing copied from Auctionator; works beside it; its prices stay a fallback; players can hide our tabs. 1.2.3 data carries over; saved data can't grow without limit. No reliance on English names. Estimates are marked, and "not enough data" is said. Nothing existing breaks without a reason given.

**Before each stage is done:** all tests and luacheck clean; mock run-through of login, open, scan, close mid-scan, search, post, cancel, buy, `/reload`, and again with Auctionator; a test that one click never does more than one action; a fresh reviewer tries to break it; README, changelog and TESTING updated in plain English; zip with only `ForeverHours/`. Then a short report. Never claim something works in the real game.
