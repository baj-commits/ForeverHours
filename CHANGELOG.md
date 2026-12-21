# ForeverHours changelog

Created by Baj. Newest version first.

## 2.0.0
Everything in the beta, plus crafting and a first screen that tells you what to do.

**New**
- **Right now** is the first thing `/fh` shows: the few best things to buy, sell, cancel, craft or farm at this moment, and why. It says so when your last scan is too old to rely on.
- **Crafting:** a panel under the crafting window shows what a recipe costs, what it brings in after the auction fee, and the profit. Point at it to see every reagent. With the auction house open too, **Search reagents** looks them all up in one click.
- The new **Crafting** tab ranks every recipe you know by what it could earn you in a day. Open each of your professions once to add its recipes.
- Reagents you can make yourself are counted at whichever is cheaper, buying or making. Vendor prices are learned when you open a vendor's shop. If a price isn't known, it says which one instead of counting it as zero.
- Costs are for the whole amount you need, so one cheap listing can't make a craft look like a bargain. If too few are listed, the rest counts at the normal price and the figure is marked "~". The daily figure allows for reagents getting dearer as you buy more.

**Changed since the beta**
- Our four auction house tabs now sit inside Blizzard's own window and look like the rest of it: its stone, buttons, lists, coins and tabs. Its title, portrait, close button and your gold stay where they are.
- Our own window (`/fh`) keeps its dark look, and no longer opens by itself with the auction house. That includes players who had it on before, because it used to be the standard. To get it back: **Open our window automatically** on the ForeverHours tab.
- The button that hung under the auction house window is gone. The ForeverHours tab has the scan and a button for our window; `/fh` and the minimap icon still work.
- Less empty space. Our window shows 8 rows instead of 7, and a short list is followed by a small price chart with the best hours and normal price of one or two items, never one giant chart.
- **Right now** adds more items (up to 6) when some kinds of advice have nothing to offer.
- **Cancelling** shows the price history, normal price and best hours of the auction you click, and how many are listed ahead of it.
- **Find** in our window now searches on our Shopping tab, where you can buy straight away.

**Fixed since the beta**
- Our auction house tabs no longer land on top of other addons' tabs, such as those of OneForAll and Cheap Upgrades. They carry on in the same row after the last tab, whoever made it. If they don't fit there, they go in a row underneath.
- Clicking another addon's tab always shows its page, and you can go straight back and forth between its tabs and ours.
- **Find** could make the game block using items from your bags while the auction house was open. It no longer switches Blizzard's page.
- Changing the quantity right after pressing **Buy** could put the old, lower total on the **Confirm** button.
- **Confirm** on the Selling tab could post the price from before your last change.
- Posting several pieces of the same gear counts them up, and says how far it got if it stops.
- Posting, buying and cancelling wait until the auction house is ready, as Blizzard's own buttons do.
- Searches: results of an old search can't end up in a new one, a search can't get stuck, and searching in Blizzard's own tab ends ours. The same goes for the sniper's last search.
- If the price the auction house gives doesn't fit the listings on screen, you're told before you confirm.
- Prices you share with another player's listings can be bought even if one of the listings is yours.
- An item no longer goes missing from the Selling tab because one damaged stack can't be sold.
- Exact names and the bag filter ignore capital letters in Russian and other languages too.
- Clicking in and out of a money setting no longer changes it. "1,234g" is understood.
- Our tabs appear on the very first visit after logging in.
- Long texts and big prices no longer run into each other or get cut off. Point at a row to see anything that was shortened.

## 2.0.0-beta
A full auction house addon: shop, sell and cancel without leaving ForeverHours. Your prices, stars and settings carry over.

**New: four tabs on the auction house window**
- **Shopping:** search by name (or an exact name), with filters for category, quality, required level, item level and price. Results show the price, how it compares with normal, and whether to buy now or wait for a cheaper hour. Click one for its last 14 days, best hours and listings, and buy it there.
- **Shopping lists:** make as many as you like, reorder them, and search a whole list with one click. Copy lists to and from friends as text, and results into a spreadsheet as CSV. Your stars are the first list.
- **Selling:** pick an item from your bags and see the suggested price and why, current listings, the fee, the deposit, what you'll keep and how long it should take to sell. Undercut by one copper, a percentage or an amount, or match the lowest. Afterwards the next item is picked for you, if you like. Right-click items to hide them.
- **Cancelling:** checks your auctions one by one and shows which are undercut and by how much. **Cancel next** cancels one per click. It says when an auction is better left up, for example because the few cheaper ones should sell soon.
- **ForeverHours:** the full scan with its progress, what has been learned so far, and every setting in one place. It can scan by itself when you open the auction house; that's off unless you switch it on.
- Right-click a column title to choose columns, click it to sort. Both are remembered. Tabs you don't want can be hidden.

**New look**
- One dark theme everywhere, with crisp thin borders at any UI scale.

**Safer**
- A second click is needed to post below vendor price or far below normal, to post what looks like a missing or extra digit, and to buy far above normal. You can always go ahead.
- Every purchase, post and cancel is one click of yours. Nothing happens by itself.

**Also**
- Item tooltips show the latest auction price and how old it is, and what a vendor pays. Hold Shift for the whole stack.
- Tooltips no longer call a price "normal" after seeing it only once or twice.
- The price helper in Blizzard's own sell window moved into the free space under the Post button.
- `/fh tabs` shows or hides all four tabs.
- Disenchant values aren't included, because there's no reliable data for Forever yet.

## 1.3.0
Better numbers, no more stutter, and a centred minimap icon. Your prices, stars and settings carry over.

**Prices that were wrong**
- Gear with a random suffix ("of the Eagle") is now really priced per suffix. On Forever, full scans were putting every suffix of an item into one price. Old mixed prices are kept in your saved data but no longer used, so this gear starts learning again from your next scan.
- The profit shown and the price suggested now use the same undercut: one copper under the cheapest. Before, profit assumed 1% under.
- Where the auction house takes whole silver only, suggested prices are whole silver.
- Deposits for items in your bags are the game's own figure for the duration you chose, and the sell helper updates when you change it. Estimates for other gear learn from real deposits.
- My Bags no longer values a huge pile as if all of it would sell. What the market won't take in about five days counts at vendor price, and it says how many to post.
- Deals: when a lower resale price means buying fewer, the cheap listings you leave behind now count as competition.
- Auctions of your other characters aren't treated as competition.
- When an item has sold out, or somebody else buys a deal, its old price and the deal disappear. A newer price you've just browsed beats an older scan.
- Stars on gear that comes with suffixes move to the suffixes themselves, so the Shopping list keeps working for them.
- Best hours stay right after a daylight-saving change.
- A second scan in the same hour no longer replaces the first one's price for that hour.

**Smoother**
- Scanning, saving and working out prices are spread over many frames. In our test setup, with 60,000 listings and 12,000 items, the longest pause went from 1.6 seconds to under a hundredth of a second.
- Lists are only rebuilt when something they show has changed.
- Farming and Flip are worked out in the background.

**Other fixes**
- The minimap icon sits in the middle of its ring, and follows square minimaps.
- Items in your reagent bag are included.
- The Blackwater auction house is recognised in every language even when the auctioneer can't be read.
- Closing the auction house before scan data arrives ends the scan at once. A scan that's being saved finishes even if you close the window, change auction house or log out.
- An unrelated blocked action no longer switches the sniper off, and the sniper key waits for the server. Items you star while it's getting ready are included.
- Your own auctions further down a long list are no longer forgotten.
- The scan timer can't get stuck if your computer's clock changes.
- The Deals list shows the best 300.

## 1.2.3
- Uses Auctionator's prices (if installed) for items without enough history: Deals, My Bags and the sell-window helper. Only prices seen in the last 3 days, plain items only, not at Blackwater. Rows say "Auctionator"; deals based on them need 15 points more profit and buy one at most. `/fh auctionator` turns it off.
- Your auctions of stackable items that aren't commodities are priced per unit, the same as search results, so undercut alerts and My Bags compare like with like.

## 1.2.2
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

## 1.2.1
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

## 1.2.0
- Deals price your resale against the cheapest listing you'd really compete with, and use the lower of recent and 14-day prices. A ↑/↓ trend is shown.
- Your own auctions are ignored as competition. New undercut alerts in My Bags.
- "Sells in ~N days" estimates; markets that are too slow are left out or marked "hold".
- Price helper in the AH sell window.
- Simpler tabs: Deals · Shopping list · My Bags · Farming · Help. Flip moved to `/fh advanced`. Plainer wording throughout.
- Blackwater detected from the auctioneer, so it works in every language. The ruleset is re-checked each AH visit.
- Fixes: scans interrupted by closing the AH are discarded, the sniper can't run twice and pauses while you're in an item, the deposit is per auction house, the Help tab fits the window, the minimap button sits on the minimap edge, and login is faster.

## 1.1.0
- Separate prices for gear variants, best hours with confidence, realistic profit, posting prices, sniper, AH button, docking, minimap button, getting-started checklist, colour-blind-safe bar.

## 1.0.0
- First release.
