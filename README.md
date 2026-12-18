# ForeverHours — created by Baj

Make gold on the **World of Warcraft: Forever** auction house. ForeverHours learns your auction house's prices while you play and tells you what to buy, what to sell, and when. Everything runs inside the game, with no apps or websites.

## Install
1. Extract the zip into `World of Warcraft\_forever_\Interface\AddOns` (you should get an `AddOns\ForeverHours` folder).
2. In game, type `/reload`.
3. Type `/fh`.

## Start
Open the auction house and press **Scan** (Blizzard allows one full scan every 15 minutes). Everything you browse is learned too. The **Help** tab has a short checklist and the best times to scan next. After a few days of scanning at different times, ForeverHours knows the best hours to buy and sell.

ForeverHours works out which auction house you're using from the character you're on: region, ruleset (Normal, PvP, RP, RP-PvP, Hardcore) and faction. When you open the neutral **Blackwater** AH (Booty Bay, Gadgetzan, Everlook), it recognises it from the auctioneer and switches back to your faction's prices when you leave. Each one is its own market with its own prices.

## Tabs
| Tab | What it shows |
|---|---|
| **Deals** | Cheap listings you can buy now and resell for a profit after the AH fee, or sell to a vendor for more than they cost. Click a row to find it in the AH. You always do the buying. |
| **Shopping list** | Items you starred: whether they're cheap now, or when they usually are. |
| **My Bags** | What your bags are worth, the price to post at, and whether to post now, wait for a better hour, hold, or sell to a vendor. It also warns when someone has undercut one of your auctions. |
| **Farming** | Items worth gathering: what you'd make a day, and the best hour to sell. |
| **Help** | Your auction house, the getting-started checklist, and tips. |

**Sniper:** with the AH open, the sniper searches your starred items first, then valuable ones, one every 3 seconds. It beeps when it finds a new deal. Your AH list changes as it searches, and it pauses while you use the AH yourself.

**Selling:** when you put an item in Blizzard's sell window, ForeverHours suggests a price and how fast it should sell. **Use** fills in the price; you still click Post.

The bar under an item shows the next 24 hours: **blue = cheap, orange = pricey**. All times are your local time.

`/fh advanced` adds a **Flip** tab (buy at the cheap hour, resell at the pricey hour) and shows the settings. `/fh help all` lists every command.

## How it counts profit
- It assumes you post a little under the cheapest listing, and it never uses a price higher than recent prices, so falling markets don't look like bargains.
- It takes off the AH fee (5%, Blackwater 15%) and the deposit you'd lose on listings that don't sell.
- It only counts as many units as the market buys in about two days. Items that would take more than about 5 days to sell are left out.
- Your own auctions are never counted as competition.
- Random-suffix gear ("of the Eagle" vs "of the Monkey") is priced separately.
- Best hours are adjusted for price trends and kept cautious until many days are seen. Items with few sightings say so.

## Good to know
- Prices are what your scans saw, not promises. "Sells per day" counts auctions that disappeared, which includes cancelled and expired ones.
- History is saved when you log out or `/reload`. The last 14 days are used, and items not seen for 21 days are forgotten. `/fh reset` forgets the current auction house.
- The deposit is the game's own number where it gives one; otherwise it's estimated from the vendor price.

## Changelog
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
