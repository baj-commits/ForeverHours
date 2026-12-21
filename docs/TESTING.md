# In-game checklist

The offline tests check the maths, the rules (one click, one action) and a simulated auction house. They can't show how the game really looks or behaves, so please try these. Turn on error popups first: `/console scriptErrors 1`.

## 2.0.0

Everything under 2.0.0-beta and 1.3.0 below still applies. The new parts:

### Our tabs inside Blizzard's window
- [ ] Open the auction house. Nothing of ours pops up: you only see Blizzard's window with four extra tabs, and nothing hangs under it.
- [ ] Click each of our tabs. The page looks like Blizzard's: same stone, red buttons, list style, coin pictures. The round portrait, title, close button and your gold stay visible and nothing covers them.
- [ ] No part of Blizzard's page shows through ours, also not near the edges or at the bottom beside your gold. Please send a screenshot of each tab.
- [ ] Our tabs are the same height and style as Blizzard's, and sit on the same line, after the last tab of any other addon. Only when there's no room are they in a row underneath.
- [ ] Go back and forth between ours and Blizzard's **Buy**, **Sell** and **Auctions**. The title changes each time, and the tab you were on can be clicked again.
- [ ] With OneForAll and Cheap Upgrades on: no tab lies on top of another. Go from one of ours to **Upgrades**, **Alts** and **OFA** and straight back. Each click shows the right page, and only one tab looks selected.
- [ ] Press **Find** in our window with the auction house open: our Shopping tab opens with that item. Then right-click a potion or bandage in your bags: no "action blocked" message.
- [ ] Press Escape on one of our tabs: the auction house closes. Open it again: it starts on Blizzard's own page.
- [ ] Drop-down menus, tick boxes, scrollbars and the filter window look like the game's and are easy to read.
- [ ] **ForeverHours** tab: **Open the ForeverHours window** opens the separate window, and closes it again.
- [ ] Switch on **Open our window automatically** and reopen the auction house: now the window comes along. Switch it off again.
- [ ] `/fh` away from the auction house: the dark window. Point at rows of a short list: the area below follows the mouse.
- [ ] **Cancelling**: click different auctions. The area below shows the right item.

### Right now
- [ ] `/fh` opens on **Right now**. The advice makes sense for your character, and matches what the other tabs say.
- [ ] Come back hours after your last scan: a line says how old it is.
- [ ] With little to do, it still lists up to 6 things, with small charts underneath that are easy to read.

### Crafting
- [ ] Open a profession. A panel sits under the window, not covering anything (try UI scale 0.64 and 1.15, and with the auction house open beside it).
- [ ] The panel doesn't get in the way of your action bars. If it does, tell me your UI scale.
- [ ] Choose a few recipes. Check one by hand: reagent prices, the total, the 5% fee.
- [ ] Open the shop of a trade supplies vendor, then look at a recipe that uses thread or vials. The price per piece is right, also for things sold in fives.
- [ ] A recipe needing more of something than is listed shows "~". Point at the panel: it says too few are listed.
- [ ] Look at another player's linked profession. Its recipes don't turn up on your Crafting tab.
- [ ] Learn a new recipe with the crafting window open. It's added to the Crafting tab.
- [ ] A recipe with an unknown price names the missing item and shows no profit.
- [ ] With the auction house open, press **Search reagents**. Our Shopping tab opens with them. Clicking a result fills in how many you need.
- [ ] Craft something with our panel showing. No "action blocked" message.
- [ ] `/fh craft` lists your recipes, on this character only.

## 2.0.0-beta

Everything under 1.3.0 below still applies. The new parts:

### The window
- [ ] Log in fresh and open the auction house for the first time: our tabs are there on that very first visit.
- [ ] Open the auction house. Four new tabs (Shopping, Selling, Cancelling, ForeverHours) sit beside Blizzard's, or in a row underneath. They don't cover anything, including the gold display.
- [ ] Click through ours and Blizzard's in any order. Each shows the right page, and the page behind never shows through.
- [ ] Please take a screenshot of each of our tabs at UI scale 0.64, 1.0 and 1.15. Look for text that's cut off or overlaps, and for uneven borders.
- [ ] Drop-down menus and dialogs open above everything. Escape closes a dialog or a text box first.

### Shopping
- [ ] Start a search, then a different one straight away. Only results of the second appear.
- [ ] Star a few items, then press **Search this list**. All of them appear with a price.
- [ ] Search for part of a name, an exact name, and with each filter. Try a search with thousands of results ("e").
- [ ] Click a stackable item, type a quantity, press **Buy**. The button changes to **Confirm** with the total. Press it. You get exactly that many for that price.
- [ ] Click a piece of gear, choose a listing, press **Buy**, then **Confirm**. You get that item for that price.
- [ ] Press **Buy**, change the quantity straight away, and press **Buy** again. The total on **Confirm** belongs to the new quantity.
- [ ] Press **Buy**, then wait a minute: the price expires and nothing is bought.
- [ ] Right-click the column titles, hide one, sort by another, `/reload`. Both are remembered.
- [ ] Export a list, make a new character's list from that text.

### Selling
- [ ] Pick a stack. The deposit equals the one in Blizzard's window for the same quantity and duration.
- [ ] Press **Post** once. One auction appears at that price, quantity and duration.
- [ ] Post a piece of gear, and gear with a suffix ("of the Eagle"). The listings shown are for that suffix.
- [ ] Post several of the same piece of gear at once. It counts up ("1 of 3 are up"), and only moves on when all are up.
- [ ] If the game wants a confirmation, the button says **Confirm** and one more click posts it. Blizzard's own question may flash up for a moment.
- [ ] Type a price below what a vendor pays. The first click only warns.
- [ ] With our Selling tab open, right-click an item in your bags. It's picked there.
- [ ] No "action blocked" message at any time.

### Cancelling
- [ ] Press **Check for undercuts**. It works through your auctions one by one.
- [ ] Press **Cancel next**. Exactly one auction is cancelled per click.
- [ ] An auction with a bid on it shows its cost and needs a second click.

### ForeverHours tab, tooltips and Auctionator
- [ ] Change each setting, `/reload`, and check it stuck.
- [ ] Switch on the automatic scan and reopen the auction house. It scans once, and not again within 15 minutes.
- [ ] Hold Shift over a stack in your bags. The tooltip adds the total for the stack (move the mouse off and on again if it doesn't).
- [ ] With Auctionator enabled: no tabs overlap (ours are probably in their own row), both addons' tabs work, no errors. Go from an Auctionator tab to one of ours and straight back: can you click it, or do you need another tab first?

## 1.3.0

**Before updating:** copy `World of Warcraft\_forever_\WTF\Account\<you>\SavedVariables\ForeverHours.lua` somewhere safe.

### After installing
- [ ] Log in. No errors, and `/fh` still shows your prices, stars and settings.
- [ ] `/reload` twice. Nothing is lost.

### Minimap icon (please take screenshots)
Take each screenshot with nothing hovering the button, then zoom in on it.
- [ ] UI scale 1.0 (Options > Graphics, or `/console uiscale 1.0`): the icon is dead centre in its ring, with no gap on any side.
- [ ] UI scale 0.64: the same.
- [ ] UI scale 1.15: the same.
- [ ] Drag the button all the way around the map. It follows the edge at an even distance.
- [ ] If you use a square minimap addon: it follows the straight edges and corners.
- [ ] `/fh minimap` hides it, and again shows it.

### Auction house
- [ ] Open the auction house. The chat line names the right one.
- [ ] Press **Scan**. The game stays smooth and the button counts up. Saving a big auction house can take about 20 to 30 seconds in the background.
- [ ] Close the auction house while the button says "Reading": it says nothing was saved. Close it while it says "Saving": it still finishes.
- [ ] Look at gear with a suffix ("of the Eagle"). After you have browsed gear once, two suffixes of the same item show different prices in tooltips.
- [ ] Put a stack in the sell window. The deposit Blizzard shows is close to what the helper took off. Press **Use**: the price fills in, and **Post** works with no "action blocked" message.
- [ ] Does Forever take copper in prices? If the price box has no copper field, the suggested price should end in whole silver.
- [ ] With the sell window open, change the duration: "you keep" goes down for a longer one.
- [ ] Put something in your reagent bag. It shows in **My Bags**.
- [ ] An auction from another of your characters isn't treated as competition.
- [ ] At a Blackwater auctioneer (Booty Bay, Gadgetzan, Everlook) the chat line says Blackwater.
- [ ] Turn on the sniper for a minute. It searches, or says the game blocked it.

### With Auctionator
- [ ] Log in with Auctionator enabled. No errors, and both work in the same visit.
