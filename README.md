# ForeverHours — created by Baj

Auction house gold-making for **World of Warcraft: Forever**. Everything runs inside the game. You don't need any app, website or download.

## Install
1. Extract the zip into `World of Warcraft\_forever_\Interface\AddOns` (you should get an `AddOns\ForeverHours` folder).
2. In game, type `/reload` (or restart the game).
3. Type `/fh`.

## Use
Open the auction house and press **Scan**. Blizzard allows one full scan per 15 minutes per account. Everything you browse is recorded too. Scan at different times of day over a few days, and the best buy and sell hours start to appear.

| Tab | What it does |
|---|---|
| **Deals** | Listings to snipe now: resell at the usual price with profit after the AH cut, or sell to a vendor for more than they cost. Click a row to search for it. Buying is always your own click. |
| **Buy** | Cheap right now, or usually cheap within the next few hours. |
| **Sell** | Your bags: what each item is worth, a suggested posting price, and whether to post now, wait for a better hour, or vendor it. |
| **Farm** | Items worth farming: usual price × how many leave the AH per day, plus the best hour to sell. |
| **Flip** | Buy at the item's cheapest hour and sell at its dearest, with profit after the AH cut. |
| **Status** | Your history, settings and commands. |

**Sniper:** with the AH open, the sniper searches your watched items (click the star on a row) first, then your most valuable items, one every 3 seconds. It beeps on new deals and pauses while you search yourself.

**Where to find it:** a ForeverHours button sits under the auction house window. The window docks beside the AH. There's also a minimap button (drag to move) and an entry in the addon menu by the minimap.

Every row shows the item's cheapest hour, dearest hour and the gap between them, in your local time. The colour strip shows the next 24 hours: green is cheap, red is expensive, grey means no data yet. Item tooltips show the same information.

## How profit is counted
Profits assume you sell about 3% under the usual price and pay the AH cut. They also subtract the deposit you're likely to lose on listings that don't sell. The deposit comes from the game where it can tell us, otherwise it's estimated from the vendor price. Deals only count as many units as the market takes in about two days. Random-suffix gear ("of the Eagle" vs "of the Monkey") is priced separately.

Best hours are adjusted for price trends (a price rising all week doesn't make late hours look expensive). They are also pulled toward normal until many days are seen, so a few noisy days can't fake a big swing. Each item shows a high, medium or low confidence rating.

## Good to know
- History starts empty. Usual prices need sightings from 5 different clock hours. Best hours need each hour seen on 3 different days. Sales speed (Farm) needs two full scans less than 2 hours apart. The addon tells you what's missing.
- Each auction house is its own market: your faction AH per ruleset, and Blackwater (Booty Bay, Gadgetzan, Everlook), which has a 15% cut instead of 5%. Neutral-AH detection uses English zone names. On other client languages, use `/fh cut 15` at Blackwater.
- Prices are what your scans saw, not promises. "Leaving the AH" counts sales but also cancelled and expired auctions.
- History is saved when you log out or `/reload` (SavedVariables `ForeverHoursDB`). 14 days are used for prices and hour patterns, and items not seen for 21 days are removed.

`/fh help` lists all commands.

## Changelog
**1.1.0**
- Random-suffix gear is priced separately.
- Best hours are adjusted for trends and for small samples, with confidence ratings.
- Profit now counts undercutting, deposit risk and how much the market can absorb.
- Posting-price suggestions on the Sell tab.
- Smarter sniper: watched items first, pauses while you search, respects the AH's search limits.
- AH button, docking beside the AH, minimap button, addon-menu entry.
- Getting-started checklist with the best times to scan next.
- Colour-blind-safe hour strip (blue = cheap, orange = dear).
- Window position is saved; Escape no longer stops the sniper.
- Layout fixes; smooth recalculation on big auction houses.

**1.0.0**: first release.
