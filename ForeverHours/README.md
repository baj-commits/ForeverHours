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
| **Sell** | Your bags: what each item is worth, and whether to post now, wait for a better hour, or vendor it. |
| **Farm** | Items worth farming: usual price × how many leave the AH per day, plus the best hour to sell. |
| **Flip** | Buy at the item's cheapest hour and sell at its dearest, with profit after the AH cut. |
| **Status** | Your history, settings and commands. |

**Sniper:** with the AH open, the sniper searches your watched items (Alt-click a row to watch it) and your most valuable items in a loop, and beeps when it finds a new deal.

Every row shows the item's cheapest hour, dearest hour and the gap between them, in your local time. The colour strip shows the next 24 hours: green is cheap, red is expensive, grey means no data yet. Item tooltips show the same information.

## Good to know
- History starts empty. Usual prices need sightings from 5 different clock hours. Best hours need each hour seen on 3 different days. Sales speed (Farm) needs two full scans less than 2 hours apart. The addon tells you what's missing.
- Each auction house is its own market: your faction AH per ruleset, and Blackwater (Booty Bay, Gadgetzan, Everlook), which has a 15% cut instead of 5%. Neutral-AH detection uses English zone names. On other client languages, use `/fh cut 15` at Blackwater.
- Prices are what your scans saw, not promises. "Leaving the AH" counts sales but also cancelled and expired auctions.
- History is saved when you log out or `/reload` (SavedVariables `ForeverHoursDB`). 14 days are used for prices and hour patterns, and items not seen for 21 days are removed.

`/fh help` lists all commands.
