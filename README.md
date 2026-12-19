ForeverHours — created by Baj

Make gold on the World of Warcraft: Forever auction house. ForeverHours learns your auction house's prices while you play and tells you what to buy, what to sell, and when. Everything runs inside the game, with no apps or websites.

Version 1.2.2 · for WoW Forever 1.60.1 (interface 16001)
CurseForge: https://www.curseforge.com/wow/addons/foreverhours
Source code: https://github.com/baj-commits/ForeverHours
Changelog: https://github.com/baj-commits/ForeverHours/blob/main/CHANGELOG.md
Download: ForeverHours-1.2.2.zip below (Assets)

INSTALL
• Extract the zip into World of Warcraft\_forever_\Interface\AddOns. You should end up with AddOns\ForeverHours\ForeverHours.toc
• In game, type /reload
• Type /fh

START
• Open the auction house and press Scan (Blizzard allows one full scan every 15 minutes). Everything you browse is learned too.
• Clicking into an item in the AH teaches ForeverHours every listing of it, including which ones are yours.
• The Help tab has a short checklist and the best times to scan next. After a few days of scanning at different times, ForeverHours knows the best hours to buy and sell.
• It always tells you when it doesn't know enough yet.

YOUR AUCTION HOUSE
• Works out which auction house you're using from the character you're on: region, ruleset (Normal, PvP, RP, RP-PvP, Hardcore) and faction. It tells you which one it picked the first time you open the AH.
• If it's ever wrong, /fh house pvp (or normal, rp, rppvp, hardcore, auto) fixes it for that character.
• Detects the neutral Blackwater AH (Booty Bay, Gadgetzan, Everlook) from the auctioneer you talk to, and switches back to your faction's prices when you leave.
• Each auction house is its own market with its own prices.

TABS
• Deals: cheap listings you can buy now and resell for a profit after the AH fee, or sell to a vendor for more than they cost. Shows how many to buy, the profit, the resale price and how fast it should sell. Click a row to find it in the AH. You always do the buying.
• Shopping list: items you starred, whether they're cheap now, or when they usually are.
• My Bags: what your bags are worth, the price to post at, and whether to post now, wait for a better hour, hold, or sell to a vendor. Warns when someone has undercut your auctions and flags items that hardly sell.
• Farming: trade goods worth gathering, what you could make a day selling a realistic share of the market, and the best hour to sell.
• Help: your auction house, the getting-started checklist, and tips.

SNIPER
• With the AH open, the sniper searches your starred items first, then valuable ones, one every 3 seconds.
• Beeps when it finds a new deal (or a cheaper listing of one) and pauses while you use the AH yourself.
• Optional key binding (Keybindings > AddOns > ForeverHours): one sniper search per key press.

SELLING
• When you put an item in Blizzard's sell window, ForeverHours suggests a price, what you'll keep, and how fast it should sell.
• Use fills in the price; you still click Post.

BEST HOURS
• The bar under an item shows the next 24 hours: blue = cheap, orange = pricey. All times are your local time.
• Item tooltips show an item's cheapest and priciest hours and normal price everywhere in the game.
• /fh advanced adds a Flip tab (buy at the cheap hour, resell at the pricey hour) and the settings. /fh help all lists every command.

HOW IT COUNTS PROFIT
• Assumes you post a little under the cheapest listing, and never values items above recent prices, so falling markets don't look like bargains.
• Takes off the AH fee (5%, Blackwater 15%) and the deposits you'd lose reposting until an item sells.
• Only counts as many units as the market buys in about two days, including cheap units you'd leave behind. Items that would take more than about 5 days to sell are left out.
• Items watched for hours without selling are marked "hardly sells" and never shown as deals.
• Your own auctions are never counted as competition.
• Random-suffix gear ("of the Eagle" vs "of the Monkey") is priced separately.
• Best hours come from full scans, are adjusted for price trends, and only count when the swing is bigger than normal price wobble. Items with few sightings say so.

GOOD TO KNOW
• Prices are what your scans saw, not promises. "Sells per day" counts listings that disappeared between scans, which includes cancelled and expired ones.
• History is saved when you log out or /reload. The last 14 days are used, and items not seen for 21 days are forgotten. /fh reset forgets the current auction house.
• The deposit is the game's own number where it gives one; otherwise it's estimated from the vendor price.
• After a daylight-saving change, best hours can be an hour off for about two weeks.
• Stars (your Shopping list) are shared by all your auction houses.
• Also learns from full scans started by other addons, such as Auctionator.

WHAT'S NEW IN 1.2.2
• Learns from AH item searches: clicking into an item gives fresh listings, your own auctions, undercut alerts and sell-window prices without a full scan.
• Full scans retry rows the game hadn't loaded yet instead of mis-pricing random-suffix gear.
• Best hours: browsing no longer makes the hours you play look cheap; swings smaller than normal price scatter are ignored; trends need more data.
• "Sells per day" is unknown until measured, and items watched for hours without selling are marked "hardly sells" (never deals, hold or vendor in My Bags).
• More honest profit: deposits counted for reposts until sold; resale accounts for cheap units left on the AH; posting prices capped near normal.
• Farming lists trade goods only and counts a realistic share of the market.
• Sales are counted by comparing listings price by price, and older sales fade by calendar time.
• Your auctions are told apart from others' by your character names; per-unit prices are read from the item type.
• Deposits of 0 are no longer trusted.
• Learns from full scans started by other addons.
• New key binding: one sniper search per key press. Automatic searches that the game blocks are remembered for the session.
• Beeps again when a cheaper listing of a known deal appears, and only for the sniper's own searches.
• `/fh house` corrects the detected ruleset. Your auction house is announced once per session.
• Icons work whatever the addon folder is called, with a warning if the folder is misnamed.
• Bag items without enough history are listed as "not enough data". Deals show "few sightings" and trends. Use is greyed out when there are no recent prices.
• Lower memory use. Every saved auction house is tidied at login. Settings changes no longer recompute all prices.
• New offline test runner (`tests/run.lua`, 15 tests) for the price maths. It runs on Lua 5.1 through 5.5, and isn't part of the addon.
• Code cleanup so it also loads on newer Lua versions (no change in game).

Full history: https://github.com/baj-commits/ForeverHours/blob/main/CHANGELOG.md
