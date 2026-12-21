-- ForeverHours: game events, and what each one sets off. Created by Baj.
local ADDON, ns = ...

local Now, Print = ns.Now, ns.Print
local On = {}

function On.ADDON_LOADED(name)
  if name == "Blizzard_AuctionHouseUI" and ns.ahOpen then C_Timer.After(0, ns.AttachTabs) end
  if name ~= ADDON then return end
  if ADDON ~= "ForeverHours" then
    print(ns.Theme.PREFIX .. "this addon is installed in a folder called \"" .. ADDON .. "\". "
      .. "Rename it to \"ForeverHours\" (directly inside Interface\\AddOns) so your saved settings and icons stay put.")
  end
  ForeverHoursDB = ns.OpenDB(ForeverHoursDB)
end

function On.PLAYER_LOGIN()
  ForeverHoursDB.alts[UnitName("player")] = true
  ns.Detect()
  local sum = ns.Store():Summary(Now())
  ns.PruneAll()
  ns.FinishMoving()
  if sum.hours == 0 then
    Print("type " .. ns.Theme.Color("accent", "/fh") .. " to open. Open the auction house and press Scan to start learning prices. "
      .. ns.Theme.Color("muted", "(created by Baj)"))
  end
  if ns.OnLogin then ns.OnLogin() end
end

function On.PLAYER_LOGOUT()
  ns.FinishScan()
  ns.SaveStore()
end

-- Notice the player's own searches, so the sniper keeps out of the way. These hooks only take note of the
-- time; they never change or replace what the game does.
local hooked
local function HookSearches()
  if hooked or not hooksecurefunc then return end
  hooked = true
  if C_AuctionHouse.SendSearchQuery then
    hooksecurefunc(C_AuctionHouse, "SendSearchQuery", function() ns.lastManualSearch = Now() end)
  end
  if C_AuctionHouse.SendBrowseQuery then
    hooksecurefunc(C_AuctionHouse, "SendBrowseQuery", function()
      if not ns.sniperQuerying then ns.lastManualSearch = Now() end
      ns.BrowseSent()
      ns.OtherSearch()
    end)
  end
  for _, name in ipairs({ "SearchForItemKeys", "SearchForFavorites" }) do
    if C_AuctionHouse[name] then hooksecurefunc(C_AuctionHouse, name, function() ns.BrowseSent() ns.OtherSearch() end) end
  end
  local bar = AuctionHouseFrame and AuctionHouseFrame.SearchBar
  if bar and bar.StartSearch then
    hooksecurefunc(bar, "StartSearch", function() ns.lastManualSearch = Now() end)
  end
end

function On.AUCTION_HOUSE_SHOW()
  ns.ahOpen = true
  ns.Detect()
  ns.neutral = ns.AtNeutralAH()
  if not ns.announced then
    ns.announced = true
    Print(("auction house: %s%s. Wrong? /fh house normal, pvp, rp, rppvp or hardcore."):format(ns.HouseName(),
      ns.rulesOverridden and " (set by you)" or ""))
  end
  if C_AuctionHouse.QueryOwnedAuctions then pcall(C_AuctionHouse.QueryOwnedAuctions, {}) end
  ns.Store()
  local function Opened()
    if not ns.ahOpen then return end
    HookSearches()
    ns.OnAHShow()
  end
  -- the first time, Blizzard's window may be made by this same event, after us
  if AuctionHouseFrame then Opened() else C_Timer.After(0, Opened) end
end

function On.AUCTION_HOUSE_CLOSED()
  if not ns.ahOpen then return end   -- the game sends this twice
  ns.ahOpen = false
  ns.SniperStop()
  ns.ScanAHClosed()
  ns.StopSearch()
  ns.StopCheck()
  ns.DropRequests()
  ns.BrowseAnswered()
  ns.ResetBuy()
  ns.DropPending()
  ns.sell.busy, ns.sell.series = nil, nil
  ns.CleanLadders()
  ns.SaveStore()
  -- back to your own faction's prices once you walk away from Blackwater
  if ns.neutral then ns.neutral = false ns.Store() end
  if ns.OnAHClosed then ns.OnAHClosed() end
end

function On.REPLICATE_ITEM_LIST_UPDATE() ns.OnReplicateList() end
function On.COMMODITY_SEARCH_RESULTS_UPDATED(itemID) ns.OnCommodityResults(itemID) end
function On.ITEM_SEARCH_RESULTS_UPDATED(itemKey) ns.OnItemResults(itemKey) end
function On.COMMODITY_SEARCH_RESULTS_ADDED(itemID) ns.OnCommodityResults(itemID) end   -- more rows of the same
function On.ITEM_SEARCH_RESULTS_ADDED(itemKey) ns.OnItemResults(itemKey) end
function On.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
  ns.BrowseAnswered()
  ns.OnBrowseResults()
  ns.ShopBrowse(C_AuctionHouse.GetBrowseResults() or {})
end
function On.AUCTION_HOUSE_BROWSE_RESULTS_ADDED(added)
  ns.BrowseAnswered()
  ns.OnBrowseResults(added)
  ns.ShopBrowse(added or {})
end
function On.AUCTION_HOUSE_BROWSE_FAILURE() ns.BrowseAnswered() ns.ShopBrowseFailed() end
function On.ITEM_KEY_ITEM_INFO_RECEIVED(itemID) ns.OnItemKeyInfo(itemID) end
function On.COMMODITY_PRICE_UPDATED(unit, total) ns.OnPriceQuoted(unit, total) end
function On.COMMODITY_PRICE_UNAVAILABLE() ns.OnPriceUnavailable() end
function On.COMMODITY_PURCHASE_SUCCEEDED() ns.OnCommodityBought() end
function On.COMMODITY_PURCHASE_FAILED() ns.OnBuyFailed() end
function On.AUCTION_HOUSE_PURCHASE_COMPLETED(auctionID) ns.OnItemBought(auctionID) end
function On.AUCTION_HOUSE_AUCTION_CREATED() ns.OnAuctionCreated() end
function On.AUCTION_CANCELED(auctionID) ns.OnAuctionCanceled(auctionID) end
function On.AUCTION_MULTISELL_UPDATE(done, total) ns.OnSeriesUpdate(done, total) end
function On.AUCTION_MULTISELL_FAILURE() ns.OnSeriesFailed() end
function On.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED()
  ns.BrowseAnswered()   -- perhaps: it doesn't say which one
  ns.OnBuyDropped()
  ns.OnPostDropped()
  ns.OnCancelDropped()
end
function On.TRADE_SKILL_SHOW()
  C_Timer.After(0, ns.AttachCrafting)   -- Blizzard's window is made by this same event
  ns.LearnRecipes()
end
function On.TRADE_SKILL_LIST_UPDATE() ns.LearnRecipes() end
function On.SKILL_LINES_CHANGED() ns.OnSkills() end
function On.MERCHANT_SHOW() ns.LearnVendor() end
function On.MERCHANT_UPDATE() ns.LearnVendor() end
function On.AUCTION_HOUSE_POST_ERROR() ns.OnPostFailed() end
function On.AUCTION_HOUSE_SHOW_ERROR()
  -- the game doesn't say which request it refuses: each of these only reacts if it was waiting for one
  ns.OnBuyFailed()
  ns.OnPostFailed()
  ns.OnCancelFailed()
end
function On.OWNED_AUCTIONS_UPDATED() ns.OnOwnedAuctions() end
function On.BAG_UPDATE_DELAYED() ns.Changed("bags") end
function On.ADDON_ACTION_BLOCKED(addon, what) if addon == ADDON then ns.OnBlocked(what) end end
On.ADDON_ACTION_FORBIDDEN = On.ADDON_ACTION_BLOCKED

local f = CreateFrame("Frame")
for event in pairs(On) do f:RegisterEvent(event) end
f:SetScript("OnEvent", function(_, event, ...) On[event](...) end)
