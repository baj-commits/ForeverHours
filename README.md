# ForeverHours — created by Baj

**Current version: 2.0.0** · for WoW Forever (interface 16001) · [Changelog](CHANGELOG.md) · [CurseForge](https://www.curseforge.com/wow/addons/foreverhours)

Make gold on the **World of Warcraft: Forever** auction house. ForeverHours learns your auction house's prices while you play and tells you what to buy, what to sell, and when. Everything runs inside the game, with no apps or websites.

## Install
- Extract the zip into `World of Warcraft\_forever_\Interface\AddOns`. You should end up with `AddOns\ForeverHours\ForeverHours.toc`.
- If you downloaded this repository as a zip (`ForeverHours-main\...`), move the inner `ForeverHours` folder directly into `AddOns`.
- In game, type `/reload`, then `/fh`.

## Start
- Open the auction house and press **Scan** (Blizzard allows one full scan every 15 minutes). Everything you browse is learned too.
- Clicking into an item in the AH teaches ForeverHours every listing of it, including which ones are yours.
- The **Help** tab has a short checklist and the best times to scan next. After a few days of scanning at different times, ForeverHours knows the best hours to buy and sell.
- It always tells you when it doesn't know enough yet.

## Your auction house
- Works out which auction house you're using from the character you're on: region, ruleset (Normal, PvP, RP, RP-PvP, Hardcore) and faction. It tells you which one it picked the first time you open the AH.
- If it's ever wrong, `/fh house pvp` (or `normal`, `rp`, `rppvp`, `hardcore`, `auto`) fixes it for that character.
- Detects the neutral **Blackwater** AH (Booty Bay, Gadgetzan, Everlook) from the auctioneer you talk to, and switches back to your faction's prices when you leave.
- Each auction house is its own market with its own prices.

## On the auction house
ForeverHours adds four tabs to the auction house window. Their pages sit inside Blizzard's window and use its look. Blizzard's own tabs keep working, and you can hide ours on the last one.

| Tab | What you do there |
|---|---|
| **Shopping** | Search by name with filters, or search a whole shopping list with one click. Each result says how its price compares with normal and whether to buy now or wait. Click one for price history, best hours and listings, and to buy. |
| **Selling** | Pick an item from your bags. See a suggested price with the reason, the listings to beat, the fee, the deposit, what you'll keep and how long it should take to sell. |
| **Cancelling** | Check your auctions for undercuts, then cancel them one click at a time. It says when leaving one up is the better choice. Click one to see its price history and what's listed ahead of it. |
| **ForeverHours** | Full scan, what has been learned, all settings, and a button that opens our own window. |

- Your stars are the first shopping list. The **...** button makes, renames, moves, deletes, imports and exports lists.
- Right-click a column title to show or hide columns, click it to sort.
- Posting too cheaply, or buying far above normal, takes a second click.

## Our own window (`/fh`)
For planning anywhere, away from the auction house too. It only opens when you ask: `/fh`, the minimap icon, or the button on our last auction house tab. If you'd like it to open together with the auction house, switch on **Open our window automatically** there.

| Tab | What it shows |
|---|---|
| **Right now** | The best few things to buy, sell, cancel, craft or farm at this moment, and why. |
| **Deals** | Cheap listings you can buy now and resell for a profit after the AH fee, or sell to a vendor for more than they cost. Shows how many to buy, the profit, the resale price and how fast it should sell. Click a row to find it in the AH. You always do the buying. |
| **Shopping list** | Items you starred: whether they're cheap now, or when they usually are. |
| **My Bags** | What your bags are worth, the price to post at, and whether to post now, wait for a better hour, hold, or sell to a vendor. Warns when someone has undercut your auctions and flags items that hardly sell. |
| **Crafting** | The recipes you know, best earners first: cost, sale price and profit after the fee. Open each profession once to add its recipes. |
| **Farming** | Trade goods worth gathering: what you could make a day selling a realistic share of the market, and the best hour to sell. |
| **Help** | Your auction house, the getting-started checklist, and tips. |

## Sniper
- With the AH open, the sniper searches your starred items first, then valuable ones, one every 3 seconds.
- It beeps when it finds a new deal (or a cheaper listing of one), and pauses while you use the AH yourself.
- Optional key binding (Keybindings > AddOns > ForeverHours): one sniper search per key press.

## Crafting
- A panel under the crafting window shows what the recipe you're looking at costs, what it brings in after the fee, and the profit.
- With the auction house open too, **Search reagents** looks them all up in one click.
- Reagents count at the cheaper of buying or making them yourself. Vendor prices are learned when you open a vendor's shop. If a price isn't known, the panel names the item instead of counting it as zero.

## Selling
- When you put an item in Blizzard's sell window, ForeverHours suggests a price, what you'll keep, and how fast it should sell.
- **Use** fills in the price; you still click Post.

## Best hours
- The bar under an item shows the next 24 hours: **blue = cheap, orange = pricey**. All times are your local time.
- Item tooltips show an item's cheapest and priciest hours and normal price everywhere in the game.
- `/fh advanced` adds a **Flip** tab (buy at the cheap hour, resell at the pricey hour) and the settings. `/fh help all` lists every command.

## How it counts profit
- It assumes you post one copper under the cheapest listing (one silver where copper isn't allowed), or whatever undercut you choose, the same price it suggests, and never values items above recent prices, so falling markets don't look like bargains.
- It takes off the AH fee (5%, Blackwater 15%) and the deposits you'd lose reposting until an item sells.
- It only counts as many units as the market buys in about two days, including cheap units you'd leave behind. Items that would take more than about 5 days to sell are left out.
- My Bags counts only what the market takes in about 5 days at the auction price, and the rest at vendor price. "~" means the sales speed isn't known yet.
- Items watched for hours without selling are marked "hardly sells" and never shown as deals.
- Your own auctions, and those of your other characters, are never counted as competition.
- Random-suffix gear ("of the Eagle" vs "of the Monkey") is priced separately. The game shows suffixes in two different ways, so ForeverHours learns which belongs to which as you browse gear or put it in your bags.
- Best hours come from full scans, are adjusted for price trends, and only count when the swing is bigger than normal price wobble. Items with few sightings say so.

## Good to know
- Prices are what your scans saw, not promises. "Sells per day" counts listings that disappeared between scans, which includes cancelled and expired ones.
- History is saved when you log out or `/reload`. The last 14 days are used, and items not seen for 21 days are forgotten. `/fh reset` forgets the current auction house.
- The deposit is the game's own number for items in your bags and for stackable goods, using the duration you last chose. For other gear it's estimated from the vendor price.
- If Auctionator is installed, its latest prices fill in for items ForeverHours hasn't seen enough yet (seen in the last 3 days, not at Blackwater). Those rows say "Auctionator"; deals based on them need a bigger margin and buy one at most. `/fh auctionator` turns this off.
- Stars (your Shopping list) are shared by all your auction houses.
- It also learns from full scans started by other addons, such as Auctionator.

## For developers
- `ForeverHours/` is the addon. `lua tests/run.lua ForeverHours/` runs the offline tests (Lua 5.1 to 5.4): the price maths, and the whole addon inside a mock game client. `lua tests/perf.lua ForeverHours/` measures the work per frame.
- [docs/PROGRESS.md](docs/PROGRESS.md) explains how the code is laid out. [docs/TESTING.md](docs/TESTING.md) is the in-game checklist.
- Full version history: [CHANGELOG.md](CHANGELOG.md).

## License
MIT. See [LICENSE](LICENSE).
