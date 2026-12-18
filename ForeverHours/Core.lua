-- ForeverHours: auction house recording, scans, sniping and settings. Created by Baj.
local ADDON, ns = ...

local floor, max, min = math.floor, math.max, math.min
local PREFIX = "|cff4fc3f7ForeverHours|r: "
function ns.Print(msg) print(PREFIX .. msg) end
local Print = ns.Print

local function Now() return (GetServerTime and GetServerTime()) or time() end
ns.Now = Now

ns.DEFAULTS = {
  lookahead = 3,      -- hours ahead the Buy list looks
  buyPct = 10,        -- "cheap" = at least this % under usual
  dealPct = 10,       -- deals need this % profit after reselling at usual minus the AH cut
  flipPct = 15,       -- flips need this % gap between the cheapest and dearest hour
  cutPct = false,     -- AH cut; false = automatic (5% faction AH, 15% Blackwater)
  minPrice = 1000,    -- ignore items usually worth less than this (copper) - 10 silver
  minTurn = 0.5,      -- ignore items with fewer est. units leaving the AH per day (when known)
  recordFloor = 20,   -- don't record history for items whose lowest price is under this (copper)
  sound = true,       -- play a sound when a sniper search finds a new deal
  tooltip = true,
  openWithAH = true,
}

function ns.Setting(k)
  local v = ForeverHoursDB.settings[k]
  if v == nil then v = ns.DEFAULTS[k] end
  return v
end

-------------------------------------------------------------------- which auction house
-- Forever has one AH per region, ruleset and faction, plus the neutral Blackwater AH
-- (Booty Bay, Gadgetzan, Everlook) with a 15% cut. Each is its own market.
local REGIONS = { [1] = "US", [2] = "KR", [3] = "EU", [4] = "TW", [5] = "CN" }
local NEUTRAL_ZONES = { ["Booty Bay"] = true, ["Gadgetzan"] = true, ["Everlook"] = true }

local function Ruleset()
  if not (C_GameRules and C_GameRules.IsGameRuleActive and Enum and Enum.GameRule) then return "Normal" end
  local R = Enum.GameRule
  local function On(rule)
    if not rule then return false end
    local ok, v = pcall(C_GameRules.IsGameRuleActive, rule)
    return ok and v == true
  end
  if On(R.HardcoreRuleset) then return "Hardcore" end
  local pvp, rp = On(R.PvPRuleset), On(R.RPRuleset)
  if pvp and rp then return "RP-PvP" end
  if pvp then return "PvP" end
  if rp then return "RP" end
  return "Normal"
end
ns.Ruleset = Ruleset

local function AtNeutralAH()
  local zone = GetZoneText and GetZoneText() or ""
  local sub = GetSubZoneText and GetSubZoneText() or ""
  return NEUTRAL_ZONES[zone] or NEUTRAL_ZONES[sub] or false
end

function ns.HouseKey()
  if ns.houseKey then return ns.houseKey end
  local region = REGIONS[GetCurrentRegion and GetCurrentRegion() or 0] or "US"
  local side = ns.neutral and "Blackwater" or (UnitFactionGroup("player") or "Alliance")
  return ("%s-%s-%s"):format(region, Ruleset(), side)
end

function ns.HouseName()
  local region, rules, side = ns.HouseKey():match("^(%w+)%-(.+)%-(%w+)$")
  return ("%s AH · %s %s"):format(side or "?", region or "?", rules or "")
end

function ns.CutPct()
  local v = ns.Setting("cutPct")
  if v then return v end
  return ns.HouseKey():find("Blackwater", 1, true) and 15 or 5
end

-------------------------------------------------------------------- the store for the current house
local store, storeKey
function ns.Store()
  local key = ns.HouseKey()
  if store and storeKey == key then return store end
  if store then store:Flush() end
  ForeverHoursDB.houses[key] = ForeverHoursDB.houses[key] or {}
  store, storeKey = ns.OpenStore(ForeverHoursDB.houses[key]), key
  store:Prune(Now())
  ns.Invalidate()
  return store
end

function ns.ResetStore() store, storeKey = nil, nil end

local statsCache
ns.version = 0
function ns.Invalidate() statsCache = nil; ns.version = ns.version + 1 end
function ns.GetStats()
  if not statsCache then statsCache = ns.Store():AllStats(Now()) end
  return statsCache
end

function ns.Context()
  local fs = ns.Store().house.fullScans
  local hasTurnover = #fs >= 2
  return {
    now = Now(), lookahead = ns.Setting("lookahead"), buyPct = ns.Setting("buyPct"),
    dealPct = ns.Setting("dealPct"), flipPct = ns.Setting("flipPct"), cutPct = ns.CutPct(),
    minPrice = ns.Setting("minPrice"), minTurn = ns.Setting("minTurn"), live = ns.live,
    hasTurnover = hasTurnover,
  }
end

-------------------------------------------------------------------- item helpers
function ns.VendorPrice(id)
  if not (C_Item and C_Item.GetItemInfo) then return nil end
  local sell = select(11, C_Item.GetItemInfo(id))
  return sell
end

-------------------------------------------------------------------- deals
ns.live = {}    -- itemID -> {price = lowest, ts}   (this session)
ns.deals = {}   -- itemID -> deal from scans/browsing (this session)
local knownDeal = {}

local function AddDeal(d, fromSniper)
  if not d then return end
  local old = ns.deals[d.id]
  if not old or d.ts >= old.ts then ns.deals[d.id] = d end
  if fromSniper and not knownDeal[d.id] and ns.Setting("sound") and PlaySound then
    pcall(PlaySound, SOUNDKIT and SOUNDKIT.AUCTION_WINDOW_OPEN or 5274)
  end
  knownDeal[d.id] = true
end

function ns.DealList()
  local out, now = {}, Now()
  for id, d in pairs(ns.deals) do
    if now - d.ts <= 30 * 60 then out[#out + 1] = d else ns.deals[id] = nil end
  end
  table.sort(out, function(a, b) return a.profit > b.profit end)
  return out
end

-------------------------------------------------------------------- browsing
local function OnBrowseResults(added)
  if not (C_AuctionHouse and C_AuctionHouse.GetBrowseResults) then return end
  local results = added or C_AuctionHouse.GetBrowseResults() or {}
  local now, st, n = Now(), ns.Store(), 0
  local floorP = ns.Setting("recordFloor")
  local ctx = ns.Context()
  for _, r in ipairs(results) do
    local id = r.itemKey and r.itemKey.itemID
    local price = r.minPrice
    if id and price and price >= floorP then
      ns.live[id] = { price = price, ts = now }
      st:Observe(id, now, price, nil, nil)
      AddDeal(ns.DealFor(id, { { price } }, st:Stats(id, now), ctx, ns.VendorPrice(id), "AH browse", now), ns.sniper.active)
      n = n + 1
    end
  end
  if n > 0 then ns.Invalidate() ns.RefreshSoon() end
end

-------------------------------------------------------------------- full scan
local scan = { state = "idle" }
ns.scan = scan

function ns.ScanCooldown()
  return max(0, 15 * 60 - (Now() - (ForeverHoursDB.lastReplicate or 0)))
end

local function Chunked(list, perFrame, fn, done)
  local i = 0
  local function step()
    local stop = min(#list, i + perFrame)
    while i < stop do i = i + 1; fn(list[i], i) end
    scan.done = i
    ns.RefreshSoon()
    if i < #list then C_Timer.After(0, step) else done() end
  end
  step()
end

local function ProcessScan(units, ts)
  local ids = {}
  for id in pairs(units) do ids[#ids + 1] = id end
  scan.state, scan.total, scan.done, scan.label = "saving", #ids, 0, "Saving"
  local st, floorP = ns.Store(), ns.Setting("recordFloor")
  local seenQty = {}
  local ctx = ns.Context()
  local deals = 0
  Chunked(ids, 800, function(id)
    local list = units[id]
    local lowest, market, qty = ns.Market(list)
    if qty > 0 and lowest >= floorP then
      seenQty[id] = qty
      st:Observe(id, ts, lowest, market, qty)
      ns.live[id] = { price = lowest, ts = ts }
    end
    local d = ns.DealFor(id, list, st:Stats(id, ts), ctx, ns.VendorPrice(id), "full scan", ts)
    if d then AddDeal(d) deals = deals + 1 end
  end, function()
    st:FullScanDone(ts, seenQty)
    scan.state = "idle"
    ns.Invalidate()
    local n = 0
    for _ in pairs(seenQty) do n = n + 1 end
    Print(("scan saved: %d items at %s%s."):format(n, ns.HouseName(),
      deals > 0 and (" - |cff5fd38d" .. deals .. " deals|r on the Deals tab") or ""))
    ns.Refresh()
  end)
end

local function ReadReplicate()
  local total = C_AuctionHouse.GetNumReplicateItems() or 0
  local idx = {}
  for i = 0, total - 1 do idx[#idx + 1] = i end
  local units, ts = {}, scan.startedAt
  scan.state, scan.total, scan.done, scan.label = "reading", total, 0, "Reading"
  Chunked(idx, 1500, function(i)
    -- name, texture, count, qualityID, usable, level, levelType, minBid, minIncrement,
    -- buyoutPrice, bidAmount, highBidder, bidderFullName, owner, ownerFullName, saleStatus, itemID, hasAllInfo
    local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID = C_AuctionHouse.GetReplicateItemInfo(i)
    if itemID and count and count > 0 and buyout and buyout > 0 then
      local l = units[itemID]
      if not l then l = {}; units[itemID] = l end
      l[#l + 1] = { floor(buyout / count), count }
    end
  end, function()
    if total == 0 then
      scan.state = "idle"
      Print("the scan returned no auctions.")
      ns.Refresh()
    else
      ProcessScan(units, ts)
    end
  end)
end

function ns.StartScan()
  if not (C_AuctionHouse and C_AuctionHouse.ReplicateItems) then Print("this client has no full-scan API.") return end
  if not ns.ahOpen then Print("open the auction house first.") return end
  if scan.state ~= "idle" then return end
  local cd = ns.ScanCooldown()
  if cd > 0 then
    Print(("Blizzard allows one full scan per 15 minutes per account. Next in %d:%02d."):format(floor(cd / 60), cd % 60))
    return
  end
  scan.state, scan.startedAt = "waiting", Now()
  ForeverHoursDB.lastReplicate = scan.startedAt
  C_AuctionHouse.ReplicateItems()
  ns.Refresh()
  C_Timer.After(45, function()
    if scan.state == "waiting" then
      scan.state = "idle"
      Print("the server sent no scan data (probably throttled). Try again in 15 minutes.")
      ns.Refresh()
    end
  end)
end

-------------------------------------------------------------------- sniper
-- Searches a list of items one after another (one search every 2 s) while the AH is open.
-- New deals play a sound. Buying is always your own click.
ns.sniper = { active = false, queue = {}, pos = 0 }

local function SniperTargets()
  local stats, now = ns.GetStats(), Now()
  local ctx = ns.Context()
  local list, seen = {}, {}
  for id in pairs(ForeverHoursDB.watch) do list[#list + 1] = id; seen[id] = true end
  -- the most valuable, fastest-moving items you have history for
  local ranked = {}
  for id, s in pairs(stats) do
    if not seen[id] and s.usual >= ctx.minPrice and s.nobs >= ns.MIN_OBS_FOR_USUAL then
      ranked[#ranked + 1] = { id = id, v = s.usual * max(1, s.turn) }
    end
  end
  table.sort(ranked, function(a, b) return a.v > b.v end)
  for i = 1, min(#ranked, 40) do list[#list + 1] = ranked[i].id end
  return list
end

local function SniperStep()
  local sn = ns.sniper
  if not sn.active then return end
  if not ns.ahOpen then sn.active = false ns.Refresh() return end
  if #sn.queue == 0 then sn.queue = SniperTargets() sn.pos = 0 end
  if #sn.queue == 0 then
    sn.active = false
    Print("sniper: no items to search yet. Scan first, or watch items with Alt-click.")
    ns.Refresh()
    return
  end
  sn.pos = sn.pos % #sn.queue + 1
  local id = sn.queue[sn.pos]
  local name = C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(id)
  if name then
    local ok = pcall(C_AuctionHouse.SendBrowseQuery, {
      searchString = name, minLevel = 0, maxLevel = 0, filters = {}, itemClassFilters = {},
      sorts = { { sortOrder = Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0, reverseSort = false } },
    })
    if not ok then
      sn.active = false
      Print("sniper: this client refused automatic searches. Use Find on the Deals list instead.")
      ns.Refresh()
      return
    end
    sn.current = name
  elseif C_Item and C_Item.RequestLoadItemDataByID then
    C_Item.RequestLoadItemDataByID(id)
  end
  ns.RefreshSoon()
  C_Timer.After(2, SniperStep)
end

function ns.ToggleSniper()
  local sn = ns.sniper
  if sn.active then sn.active = false ns.Refresh() return end
  if not ns.ahOpen then Print("open the auction house first.") return end
  sn.active, sn.queue = true, SniperTargets()
  Print(("sniper on: searching %d items in a loop, every 2 s. New deals beep."):format(#sn.queue))
  SniperStep()
end

function ns.ToggleWatch(id)
  if ForeverHoursDB.watch[id] then ForeverHoursDB.watch[id] = nil else ForeverHoursDB.watch[id] = true end
  ns.sniper.queue = {}
  return ForeverHoursDB.watch[id]
end

-- Put an item in the AH search box and search (you buy with your own click).
function ns.SearchAH(id)
  local name = C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(id)
  if not name then Print("item not loaded yet, try again in a second.") return end
  if not ns.ahOpen then Print("open the auction house to search for " .. name .. ".") return end
  local bar = AuctionHouseFrame and AuctionHouseFrame.SearchBar
  local ok = bar and pcall(function()
    if AuctionHouseFrame.SetDisplayMode and AuctionHouseFrameDisplayMode then
      AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
    end
    bar:SetSearchText(name)
    bar:StartSearch()
  end)
  if not ok then Print("search for: " .. name) end
end

-------------------------------------------------------------------- bags
function ns.BagItems()
  local out, byId = {}, {}
  if not (C_Container and C_Container.GetContainerNumSlots) then return out end
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if info and info.itemID and not info.isBound then
        local e = byId[info.itemID]
        if not e then
          e = { id = info.itemID, count = 0, vendor = ns.VendorPrice(info.itemID) or 0 }
          byId[info.itemID] = e
          out[#out + 1] = e
        end
        e.count = e.count + (info.stackCount or 1)
      end
    end
  end
  return out
end

-------------------------------------------------------------------- events
local f = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_LOGOUT", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED",
  "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "REPLICATE_ITEM_LIST_UPDATE", "BAG_UPDATE_DELAYED" }) do
  f:RegisterEvent(e)
end
f:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" and arg1 == ADDON then
    ForeverHoursDB = ForeverHoursDB or {}
    local db = ForeverHoursDB
    db.version = 2
    db.houses = db.houses or {}
    db.settings = db.settings or {}
    db.watch = db.watch or {}
  elseif event == "PLAYER_LOGIN" then
    local sum = ns.Store():Summary(Now())
    if sum.hours == 0 then
      Print("|cff8a93a3created by Baj|r - open the auction house and press Scan to start your price history. /fh")
    end
  elseif event == "PLAYER_LOGOUT" then
    if store then store:Flush() end
  elseif event == "AUCTION_HOUSE_SHOW" then
    ns.ahOpen = true
    ns.neutral = AtNeutralAH()
    ns.Store()
    ns.Invalidate()
    if ns.Setting("openWithAH") then ns.Show() else ns.Refresh() end
  elseif event == "AUCTION_HOUSE_CLOSED" then
    ns.ahOpen = false
    ns.sniper.active = false
    if store then store:Flush() end
    ns.Refresh()
  elseif event == "REPLICATE_ITEM_LIST_UPDATE" then
    if scan.state == "waiting" then
      scan.state = "reading"
      C_Timer.After(0.5, ReadReplicate)
    end
  elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
    OnBrowseResults()
  elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
    OnBrowseResults(arg1)
  elseif event == "BAG_UPDATE_DELAYED" then
    ns.version = ns.version + 1
    ns.RefreshSoon()
  end
end)
