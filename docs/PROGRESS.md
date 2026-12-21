# Progress on ForeverHours 2.0

A new session can continue from this file alone. The full brief is summarised at the bottom.

**Branch:** `release/2.0` (from 1.2.3 on `main`). Nothing is pushed, merged or published until Baj says so.

## Where things are
| Stage | Release | State |
|---|---|---|
| 1 | 1.3.0: audit, fixes, speed, minimap icon | in review |
| 2 | 2.0.0-beta: theme, Shopping, Selling, Cancelling and ForeverHours tabs, tooltips, warnings | not started |
| 3 | 2.0.0: crafting, "what should I do right now?", polish | not started |

## How the code is laid out
`ForeverHours/` in load order (see the .toc):
- **Pure Lua, tested without the game:** `Jobs.lua` (work in small slices, pausable sort), `Price.lua` (the only undercut and deposit rules), `History.lua` (saved prices, statistics), `Advice.lua` (deals, bags, farming, flips).
- **Game side:** `Core.lua` (settings, which auction house, store, change counters, background lists, saved-data upgrades), `Items.lua` (item keys, random suffixes, deposits, bags), `Market.lua` (deals, browsing, item searches, own auctions), `Scan.lua`, `Sniper.lua`, `Events.lua` (last).
- **`UI/`:** `Format`, `Widgets`, `Rows`, `Window`, `Tooltip`, `SellHelper`, `Minimap`, `Slash`.

Rules of the code:
- Long loops go in `ns.Job(name, fn)` and call `pause()`. Never pause inside `pcall`, a sort comparison, or a `pairs()` loop over a shared table.
- After changing data call `ns.Changed("prices" | "scan" | "deals" | "bags" | "mine" | "watch" | "settings" | "house")`. `DEPENDS` in `UI/Window.lua` says which tab cares.
- Every price suggestion goes through `ns.Undercut` / `ns.PostPrice` with `ctx`.
- Item keys: `itemID`, `"itemID:suffix"`, or `"itemID:b<bonus>"` until the suffix is learned (see `Items.lua`).

## Testing
- `lua tests/run.lua ForeverHours/` runs everything (Lua 5.1 to 5.4). Without Lua: `pip install lupa`, then `python tests/runlua.py 5.1 tests/run.lua ForeverHours/`.
- `lua tests/perf.lua ForeverHours/` measures work per frame. `luacheck ForeverHours tests` must be clean.
- `tests/mock.lua` is a mock game client. It checks every `C_AuctionHouse` call and event name against `tests/forever_api.lua`, which `tests/gen_api.py` makes from Blizzard's interface code (github.com/Gethe/wow-ui-source, branch `forever`). It blocks restricted calls outside a click and records more than one per click.
- `tests/fixture_1_2_3.lua` is saved data made by the real 1.2.3.

## Things learned about Forever
- Links carry a random suffix as a bonus ID; the auction house's item keys use a different number. Nothing in the API translates one to the other, so pairs are learned when both are visible.
- `SupportsCopperValues()` can be false: then only whole silver is accepted.
- Bags 0 to 5 hold sellable items; 5 is the reagent bag.
- Crafting is `Blizzard_Professions` with a `Camelot` override.
- Restricted calls (post, cancel, bid, start commodity purchase) work from ordinary addon code as long as they come directly from a click.
