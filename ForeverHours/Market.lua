-- ForeverHours: learns from everything the auction house shows (browsing, item searches, your own
-- auctions) and keeps the list of deals. Created by Baj.
local _, ns = ...

local floor, max, min = math.floor, math.max, math.min
local Now = ns.Now

-------------------------------------------------------------------- deals
ns.MAX_DEALS = 300     -- the list shows the best this many
local tidied = 0
local knownDeal = {}   -- "key:priceBucket" -> time first seen, so a cheaper listing beeps again

function ns.AddDeal(d, fromSniper)
  if not d then return end
  local old = ns.deals[d.id]
  if not old or d.ts >= old.ts then ns.deals[d.id] = d end
  local bucket = d.id .. ":" .. floor(math.log(max(d.price, 1)) / math.log(1.05))
  if fromSniper and not knownDeal[bucket] and ns.Setting("sound") and PlaySound then
    pcall(PlaySound, SOUNDKIT and SOUNDKIT.AUCTION_WINDOW_OPEN or 5274)
  end
  knownDeal[bucket] = knownDeal[bucket] or Now()
end

function ns.DealList()
  local out, now = {}, Now()
  for id, d in pairs(ns.deals) do
    if now - d.ts <= 30 * 60 then out[#out + 1] = d else ns.deals[id] = nil end
  end
  if now - tidied > 60 then
    tidied = now
    for k, t in pairs(knownDeal) do if now - t > 30 * 60 then knownDeal[k] = nil end end
  end
  return ns.Best(out, ns.MAX_DEALS, "profit")
end

-- The same for the screen: list, still being updated. With thousands of deals it's worked out in the background.
local best = { list = {} }
function ns.ShownDeals()
  local key = (ns.versions.deals or 0) .. ":" .. (ns.versions.house or 0) .. ":" .. (ns.versions.settings or 0) .. ":" .. floor(Now() / 300)
  if best.key == key then return best.list, false end
  if best.house ~= ns.versions.house then best = { list = {}, house = ns.versions.house } end   -- not the last place's deals
  if (best.count or 0) < 1000 then
    local n = 0
    for _ in pairs(ns.deals) do n = n + 1 if n >= 1000 then break end end
    if n < 1000 then best.list, best.key, best.count = ns.DealList(), key, 0 return best.list, false end
  end
  if not ns.JobRunning("list deals") then
    local all, now, house = {}, Now(), ns.versions.house
    ns.Job("list deals", function(pause)
      for _, d in pairs(ns.deals) do all[#all + 1] = d end
      pause()
      local fresh = {}
      for i = 1, #all do
        pause()
        if now - all[i].ts <= 30 * 60 then fresh[#fresh + 1] = all[i] end
      end
      local list = ns.Best(fresh, ns.MAX_DEALS, "profit", pause)
      if house == ns.versions.house then best = { list = list, key = key, count = #fresh, house = house } end
      ns.Emit("changed", "dealsReady")
    end)
  end
  return best.list, true
end

-------------------------------------------------------------------- browsing
-- True while the newest browse results come from the sniper's own search (not yours).
local function FromSniper()
  return (Now() - (ns.sniperQueryAt or 0) <= 4) and (ns.lastManualSearch or 0) < (ns.sniperQueryAt or 0)
end

local waiting = {}   -- result pages not looked at yet

local function ReadBrowse(pause)
  while waiting[1] do
    local page = table.remove(waiting, 1)
    local st, now, ctx, n = page.store, page.ts, ns.Context(), 0
    local floorP = ns.Setting("recordFloor")
    for _, r in ipairs(page.results) do
      pause()
      if st ~= ns.Store() then break end
      local id, price = ns.KeyFromItemKey(r.itemKey), r.minPrice
      if type(id) == "string" and not st.house.names[id] then
        local link = ns.Ask(C_AuctionHouse.GetItemKeySampleLink, r.itemKey)
        ns.LearnSuffix(link, r.itemKey)
        ns.LearnName(id, link)
      end
      -- a result that includes your own listing may show YOUR price as the lowest; those items are
      -- learned from the item search instead (when you click into them)
      if id and price and price >= floorP and not r.containsOwnerItem then
        ns.live[id] = { price = price, ts = now }
        st:Observe(id, now, price, nil, nil)
        local deal = ns.DealFor(id, { { price } }, ns.StatsOr(st:Stats(id, now), ctx, id), ctx, ns.VendorPrice(id), "AH browse", now)
        if deal then ns.AddDeal(deal, page.sniper)
        elseif ns.deals[id] and ns.deals[id].ts <= now then ns.deals[id] = nil end   -- somebody was faster
        st:Save(id)
        n = n + 1
      end
    end
    if n > 0 then ns.Changed("prices", "deals") end
  end
end

function ns.OnBrowseResults(added)
  if not (C_AuctionHouse and C_AuctionHouse.GetBrowseResults) then return end
  local results = added or C_AuctionHouse.GetBrowseResults() or {}
  if #results == 0 then return end
  if #waiting >= 20 then table.remove(waiting, 1) end
  waiting[#waiting + 1] = { results = results, ts = Now(), sniper = FromSniper(), store = ns.Store() }
  if not ns.JobRunning("browse") then ns.Job("browse", ReadBrowse) end
end

-------------------------------------------------------------------- item / commodity search results
-- When you click into an item (or the sell window loads listings), the AH sends every listing of it,
-- marked when it's yours. That gives exact, fresh competition for the items you care about most.
-- full = false: the auction house has more rows than it sent so far.
local function ApplyListings(key, others, mineList, now, full)
  table.sort(others, function(a, b) return a[1] < b[1] end)
  ns.ladder[key], ns.ladderAt[key] = others, now
  ns.live[key] = others[1] and { price = others[1][1], ts = now } or nil
  -- replace your auctions of this item with what the search just showed
  local keep = {}
  local shown = {}
  for _, a in ipairs(mineList) do shown[a.unit] = true end
  for _, a in ipairs(ns.mine) do
    if a.key ~= key or (full == false and not shown[a.unit]) then keep[#keep + 1] = a end
  end
  for _, a in ipairs(mineList) do keep[#keep + 1] = a end
  ns.mine = keep
  local st = ns.Store()
  if others[1] then
    if others[1][1] >= ns.Setting("recordFloor") then st:Observe(key, now, others[1][1], nil, nil) end
    local units = {}
    for i, u in ipairs(others) do units[i] = { u[1], u[2] } end
    local ctx = ns.Context()
    local deal = ns.DealFor(key, units, ns.StatsOr(st:Stats(key, now), ctx, key), ctx, ns.VendorPrice(key), "AH search", now, others)
    if deal then ns.AddDeal(deal) else ns.deals[key] = nil end
    st:Save(key)
  else
    ns.deals[key] = nil   -- nothing left to buy
  end
  ns.Emit("listings", key)
  ns.Changed("prices", "deals", "mine")
end

function ns.OnCommodityResults(itemID)
  if not (itemID and C_AuctionHouse.GetNumCommoditySearchResults) then return end
  local others, mineList = {}, {}
  for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) or 0 do
    local r = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
    if r and r.unitPrice and r.quantity and r.quantity > 0 then
      local own = r.containsOwnerItem and min(r.numOwnerItems or r.quantity, r.quantity) or 0
      -- another of your characters: the count isn't given, so only when nobody else is at this price
      if r.containsAccountItem and not r.containsOwnerItem and r.totalNumberOfOwners == 1 then own = r.quantity end
      if r.quantity - own > 0 then others[#others + 1] = { r.unitPrice, r.quantity - own } end
      if own > 0 and r.containsOwnerItem then mineList[#mineList + 1] = { key = itemID, unit = r.unitPrice, qty = own } end
    end
  end
  ApplyListings(itemID, others, mineList, Now(), ns.Ask(C_AuctionHouse.HasFullCommoditySearchResults, itemID))
end

function ns.OnItemResults(itemKey)
  if not (itemKey and C_AuctionHouse.GetNumItemSearchResults) then return end
  local now, byKey = Now(), {}
  local function Entry(key)
    byKey[key] = byKey[key] or { others = {}, mine = {} }
    return byKey[key]
  end
  for i = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0 do
    local r = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    if r then
      ns.LearnSuffix(r.itemLink, r.itemKey)
      local key = ns.KeyFromItemKey(r.itemKey or itemKey)
      if type(key) == "number" then key = ns.KeyFromLink(r.itemLink) or key end
      ns.LearnName(key, r.itemLink)
      local e = Entry(key)
      -- buyoutAmount here is the per-item price (it's what Blizzard's sell window copies as "per item")
      if r.buyoutAmount and r.buyoutAmount > 0 then
        local q = max(1, r.quantity or 1)
        if r.containsOwnerItem then e.mine[#e.mine + 1] = { key = key, unit = r.buyoutAmount, qty = q }
        elseif not r.containsAccountItem then e.others[#e.others + 1] = { r.buyoutAmount, q } end
      end
    end
  end
  if not next(byKey) then Entry(ns.KeyFromItemKey(itemKey)) end   -- none listed: forget the old ones
  local full = ns.Ask(C_AuctionHouse.HasFullItemSearchResults, itemKey)
  -- The sell window searches every suffix at once (no item level or suffix in the key), so a suffix we knew
  -- about that isn't in the results has sold out.
  if full ~= false and (itemKey.itemSuffix or 0) == 0 and (itemKey.itemLevel or 0) == 0 and ns.MayVary(itemKey.itemID) then
    local prefix = itemKey.itemID .. ":"
    for _, t in ipairs({ ns.ladder, ns.live, ns.deals }) do
      for key in pairs(t) do if type(key) == "string" and key:sub(1, #prefix) == prefix then Entry(key) end end
    end
  end
  for key, e in pairs(byKey) do ApplyListings(key, e.others, e.mine, now, full) end
end

-------------------------------------------------------------------- your own auctions
function ns.OnOwnedAuctions()
  ns.owned = {}
  ns.mine = ns.ReadOwnedAuctions(C_AuctionHouse, function(a)
    ns.LearnSuffix(a.itemLink, a.itemKey, true)
    local key = a.itemKey and ns.KeyFromItemKey(a.itemKey)
    if type(key) ~= "string" then key = a.itemLink and ns.KeyFromLink(a.itemLink) or key end
    ns.LearnName(key, a.itemLink)
    ns.owned[#ns.owned + 1] = { id = a.auctionID, key = key, itemKey = a.itemKey, link = a.itemLink, unit = a.buyoutAmount, qty = a.quantity,
      left = a.timeLeftSeconds, bidder = a.bidder }
    return key
  end, Enum.AuctionStatus and Enum.AuctionStatus.Active)
  ns.mineTs = Now()
  ns.Changed("mine")
end

-------------------------------------------------------------------- searching for you
-- Put an item in the AH search box and search (you buy with your own click).
function ns.SearchAH(key)
  local id = ns.ItemIDOf(key)
  local name = id and C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(id)
  if not name then ns.Print("item not loaded yet, try again in a second.") return end
  if not ns.ahOpen then ns.Print("open the auction house to search for " .. name .. ".") return end
  if ns.Setting("tabShop") and ns.OpenAHTab("shop") then ns.SearchFor({ { k = key } }, name) return end
  -- Our Shopping tab is hidden: use Blizzard's. Never switch its page from here. Its right-click in your bags reads
  -- which page is open, and the game blocks using items if an addon has set that.
  local ah = AuctionHouseFrame
  local onBuy = AuctionHouseFrameDisplayMode and ah and ah.GetDisplayMode and ah:GetDisplayMode() == AuctionHouseFrameDisplayMode.Buy
  local ok = ah and ah.SearchBar and pcall(function()
    ah.SearchBar:SetSearchText(name)
    if onBuy then
      ns.CloseAHTab()
      ah.SearchBar:StartSearch()
      ns.lastManualSearch = Now()
    end
  end)
  if ok and not onBuy then ns.Print("to find " .. name .. ", click Blizzard's Buy tab and then Search.") end
  if not ok then ns.Print("search for: " .. name) end
end
