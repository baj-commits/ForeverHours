# In-game checklist

The offline tests check the maths, the rules (one click, one action) and a simulated auction house. They can't show how the game really looks or behaves, so please try these. Turn on error popups first: `/console scriptErrors 1`.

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
