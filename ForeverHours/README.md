# ForeverHours — created by Baj

Make gold on the **World of Warcraft: Forever** auction house. ForeverHours learns your auction house's prices while you play and tells you what to buy, what to sell, and when. Everything runs inside the game, with no apps or websites.

## Install
1. Extract the zip into `World of Warcraft\_forever_\Interface\AddOns`. You must end up with `AddOns\ForeverHours\ForeverHours.toc`. If you downloaded the source from GitHub and got `ForeverHours-main\ForeverHours-main\ForeverHours`, move the inner `ForeverHours` folder directly into `AddOns`.
2. In game, type `/reload`.
3. Type `/fh`.

## Start
Open the auction house and press **Scan** (Blizzard allows one full scan every 15 minutes). Everything you browse is learned too. The **Help** tab has a short checklist and the best times to scan next. After a few days of scanning at different times, ForeverHours knows the best hours to buy and sell.

ForeverHours works out which auction house you're using from the character you're on: region, ruleset (Normal, PvP, RP, RP-PvP, Hardcore) and faction. It says which one it picked the first time you open the AH; if it's ever wrong, `/fh house pvp` (or normal, rp, rppvp, hardcore, auto) corrects it for that character. When you open the neutral **Blackwater** AH (Booty Bay, Gadgetzan, Everlook), it recognises it from the auctioneer and switches back to your faction's prices when you leave. Each one is its own market with its own prices.

## Tabs
| Tab | What it shows |
|---|---|
| **Deals** | Cheap listings you can buy now and resell for a profit after the AH fee, or sell to a vendor for more than they cost. Click a row to find it in the AH. You always do the buying. |
| **Shopping list** | Items you starred: whether they're cheap now, or when they usually are. |
| **My Bags** | What your bags are worth, the price to post at, and whether to post now, wait for a better hour, hold, or sell to a vendor. It also warns when someone has undercut one of your auctions. |
| **Farming** | Trade goods worth gathering: what you could make a day selling about a quarter of what the market buys, and the best hour to sell. |
| **Help** | Your auction house, the getting-started checklist, and tips. |

**Sniper:** with the AH open, the sniper searches your starred items first, then valuable ones, one every 3 seconds. It beeps when it finds a new deal (or a cheaper listing of one). Your AH list changes as it searches, and it pauses while you use the AH yourself. If the game ever blocks automatic searches, bind a key to **ForeverHours: next sniper search** (Keybindings > AddOns) and press it to search one item at a time.

**Clicking into an item** in the AH also teaches ForeverHours every listing of it, including which ones are yours, so undercut alerts and posting prices are up to date without a full scan.

**Selling:** when you put an item in Blizzard's sell window, ForeverHours suggests a price and how fast it should sell. **Use** fills in the price; you still click Post.

The bar under an item shows the next 24 hours: **blue = cheap, orange = pricey**. All times are your local time.

`/fh advanced` adds a **Flip** tab (buy at the cheap hour, resell at the pricey hour) and shows the settings. `/fh help all` lists every command.

## How it counts profit
- It assumes you post a little under the cheapest listing, and it never uses a price higher than recent prices, so falling markets don't look like bargains.
- It takes off the AH fee (5%, Blackwater 15%) and the deposits you'd lose reposting until it sells.
- It only counts as many units as the market buys in about two days. Items that would take more than about 5 days to sell are left out.
- Your own auctions are never counted as competition.
- Random-suffix gear ("of the Eagle" vs "of the Monkey") is priced separately.
- Best hours come from full scans (browsing only fills gaps), are adjusted for price trends, and only count when the swing is bigger than normal price scatter. Items with few sightings say so, and deals need a reasonable amount of history.
- Items that were watched for hours without selling are marked "hardly sells" and never shown as deals.

## Good to know
- Prices are what your scans saw, not promises. "Sells per day" counts listings that disappeared between scans, which includes cancelled and expired ones.
- Hours follow your computer's clock. After a daylight-saving change, best hours can be an hour off for about two weeks.
- Stars (your Shopping list) are shared by all your auction houses.
- History is saved when you log out or `/reload`. The last 14 days are used, and items not seen for 21 days are forgotten. `/fh reset` forgets the current auction house.
- The deposit is the game's own number where it gives one; otherwise it's estimated from the vendor price.
- If Auctionator is installed, its latest prices fill in for items ForeverHours hasn't seen enough yet (seen in the last 3 days, not at Blackwater). Those rows say "Auctionator"; deals based on them need a bigger margin and buy one at most. `/fh auctionator` turns this off.

## Changelog
**1.2.3**
- Uses Auctionator's prices (if installed) for items without enough history: Deals, My Bags and the sell-window helper. Only prices seen in the last 3 days, plain items only, not at Blackwater. Rows say "Auctionator"; deals based on them need 15 points more profit and buy one at most. `/fh auctionator` turns it off.
- Your auctions of stackable items that aren't commodities are priced per unit, the same as search results, so undercut alerts and My Bags compare like with like.

**1.2.2**
- Learns from AH item searches: clicking into an item gives fresh listings, your own auctions, undercut alerts and sell-window prices without a full scan.
- Full scans retry rows the game hadn't loaded yet instead of mis-pricing random-suffix gear.
- Best hours: browsing no longer makes the hours you play look cheap; swings smaller than normal price scatter are ignored; trends need more data.
- "Sells per day" is unknown until measured, and items watched for hours without selling are marked "hardly sells" (never deals, hold or vendor in My Bags).
- More honest profit: deposits counted for reposts until sold; resale accounts for cheap units left on the AH; posting prices capped near normal.
- Farming lists trade goods only and counts a realistic share of the market.
- Sales are counted by comparing listings price by price, and older sales fade by calendar time.
- Your auctions are told apart from others' by your character names; per-unit prices are read from the item type.
- Deposits of 0 are no longer trusted.
- Learns from full scans started by other addons.
- New key binding: one sniper search per key press. Automatic searches that the game blocks are remembered for the session.
- Beeps again when a cheaper listing of a known deal appears, and only for the sniper's own searches.
- `/fh house` corrects the detected ruleset. Your auction house is announced once per session.
- Icons work whatever the addon folder is called, with a warning if the folder is misnamed.
- Bag items without enough history are listed as "not enough data". Deals show "few sightings" and trends. Use is greyed out when there are no recent prices.
- Lower memory use. Every saved auction house is tidied at login. Settings changes no longer recompute all prices.
- New offline test runner (`tests/run.lua`, 15 tests) for the price maths. It runs on Lua 5.1 through 5.5, and isn't part of the addon.
- Code cleanup so it also loads on newer Lua versions (no change in game).

**1.2.1**
- Items from your first scan now show up straight away (before, they appeared only after you closed the AH).
- Browse results that include your own listing are ignored, so you never undercut yourself.
- Fixed "Sell to a vendor (0c)" when the vendor price hasn't loaded.
- "No recent prices - scan first" instead of a stale price.
- The Shopping list uses the same "normal" price as the other tabs, and says "cheap around now" during the cheap hour.
- Back to your faction's prices after leaving Blackwater.
- Safer handling of your own auctions (per-unit or per-stack prices) and of gear variants.
- The sniper doesn't search over your own category browsing.
- Smoother updates while browsing and sniping.
- Deals show the actual price to post at.
- `/fh min 1.5g` works.

**1.2.0**
- Deals price your resale against the cheapest listing you'd really compete with, and use the lower of recent and 14-day prices. A ↑/↓ trend is shown.
- Your own auctions are ignored as competition. New undercut alerts in My Bags.
- "Sells in ~N days" estimates; markets that are too slow are left out or marked "hold".
- Price helper in the AH sell window.
- Simpler tabs: Deals · Shopping list · My Bags · Farming · Help. Flip moved to `/fh advanced`. Plainer wording throughout.
- Blackwater detected from the auctioneer, so it works in every language. The ruleset is re-checked each AH visit.
- Fixes: scans interrupted by closing the AH are discarded, the sniper can't run twice and pauses while you're in an item, the deposit is per auction house, the Help tab fits the window, the minimap button sits on the minimap edge, and login is faster.

**1.1.0**: separate prices for gear variants, best hours with confidence, realistic profit, posting prices, sniper, AH button, docking, minimap button, getting-started checklist, colour-blind-safe bar.

**1.0.0**: first release.
