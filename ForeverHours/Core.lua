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
  openWithAH = true,  -- open (docked beside the AH) when you open the auction house
  dock = true,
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

-- Statistics for every item are worked out a slice at a time (1,000 items per frame) so a big
-- auction house never freezes the game; until a pass finishes, the previous results are shown.
local statsCache, lastStats, job
ns.version = 0
function ns.Invalidate()
  statsCache = nil
  ns.version = ns.version + 1
  if job then job.stale = true end
end

local function StartStatsJob()
  local st, now = ns.Store(), Now()
  local keys = {}
  for k in pairs(st.house.items) do keys[#keys + 1] = k end
  job = { stale = false }
  local myJob, out, i = job, {}, 0
  ns.crunching = true
  local function step()
    if job ~= myJob then return end
    local stop = math.min(#keys, i + 1000)
    while i < stop do
      i = i + 1
      local s = st:Stats(keys[i], now)
      if s then out[keys[i]] = s end
    end
    if i < #keys then C_Timer.After(0, step) return end
    job, ns.crunching = nil, false
    lastStats = out
    if not myJob.stale then statsCache = out end
    ns.version = ns.version + 1
    ns.RefreshSoon()
  end
  step()
end

function ns.GetStats()
  if statsCache then return statsCache end
  if not job then StartStatsJob() end
  return statsCache or lastStats or {}
end

function ns.Context()
  local fs = ns.Store().house.fullScans
  local hasTurnover = #fs >= 2
  return {
    now = Now(), lookahead = ns.Setting("lookahead"), buyPct = ns.Setting("buyPct"),
    dealPct = ns.Setting("dealPct"), flipPct = ns.Setting("flipPct"), cutPct = ns.CutPct(),
    minPrice = ns.Setting("minPrice"), minTurn = ns.Setting("minTurn"), live = ns.live,
    hasTurnover = hasTurnover, deposit = ns.Deposit, ladder = ns.ladder,
  }
end

-------------------------------------------------------------------- item keys
-- Random-suffix gear ("of the Eagle") is a different market from "of the Monkey", so such items are
-- keyed "itemID:suffixID"; everything else by its plain itemID.
function ns.ItemIDOf(key)
  if type(key) == "number" then return key end
  return tonumber(tostring(key):match("^(%d+)"))
end

local function MakeKey(id, suffix)
  suffix = tonumber(suffix)
  if suffix and suffix ~= 0 then return id .. ":" .. suffix end
  return id
end

function ns.KeyFromLink(link)
  if type(link) ~= "string" then return nil end
  local id, suffix = link:match("item:(%d+):[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d*)")
  if not id then id = link:match("item:(%d+)") end
  return id and MakeKey(tonumber(id), suffix)
end

function ns.KeyFromItemKey(ik)
  return ik and ik.itemID and MakeKey(ik.itemID, ik.itemSuffix)
end

function ns.ItemName(key)
  local names = ForeverHoursDB.houses[ns.HouseKey()] and ForeverHoursDB.houses[ns.HouseKey()].names
  local n = names and names[key]
  if n then return n end
  local id = ns.ItemIDOf(key)
  local base = id and C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(id)
  if base and type(key) == "string" then return base .. " (variant)" end
  return base
end

function ns.VendorPrice(key)
  local id = ns.ItemIDOf(key)
  if not (id and C_Item and C_Item.GetItemInfo) then return nil end
  return select(11, C_Item.GetItemInfo(id))
end

-- Expected deposit for one unit on a medium-length listing. Uses the game's own calculation when it
-- answers for this item; otherwise an estimate from the vendor price (15%, x5 at Blackwater).
local depCache = {}
function ns.Deposit(key)
  local v = depCache[key]
  if v then return v end
  local id = ns.ItemIDOf(key)
  if C_AuctionHouse and C_AuctionHouse.CalculateCommodityDeposit and id then
    local ok, d = pcall(C_AuctionHouse.CalculateCommodityDeposit, id, 2, 1)
    if ok and type(d) == "number" and d >= 0 then v = d end
  end
  if not v then
    v = math.floor((ns.VendorPrice(key) or 0) * 0.15 * (ns.HouseKey():find("Blackwater", 1, true) and 5 or 1))
  end
  depCache[key] = v
  return v
end

-------------------------------------------------------------------- deals
ns.live = {}    -- key -> {price = lowest, ts}   (this session)
ns.ladder = {}  -- key -> { {unitPrice, qty}, ... } from the latest full scan (this session)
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
    local id = ns.KeyFromItemKey(r.itemKey)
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
  ns.ladder = {}
  local ctx = ns.Context()
  local deals = 0
  Chunked(ids, 800, function(id)
    local list = units[id]
    local lowest, market, qty = ns.Market(list)
    ns.ladder[id] = list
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
  local names = ns.Store().house.names
  scan.state, scan.total, scan.done, scan.label = "reading", total, 0, "Reading"
  Chunked(idx, 1500, function(i)
    -- name, texture, count, qualityID, usable, level, levelType, minBid, minIncrement,
    -- buyoutPrice, bidAmount, highBidder, bidderFullName, owner, ownerFullName, saleStatus, itemID, hasAllInfo
    local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID = C_AuctionHouse.GetReplicateItemInfo(i)
    if itemID and count and count > 0 and buyout and buyout > 0 then
      local key = itemID
      local link = C_AuctionHouse.GetReplicateItemLink and C_AuctionHouse.GetReplicateItemLink(i)
      if link then
        key = ns.KeyFromLink(link) or itemID
        if type(key) == "string" and not names[key] then names[key] = link:match("%[(.-)%]") end
      end
      local l = units[key]
      if not l then l = {}; units[key] = l end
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
  table.sort(list, function(a, b) return tostring(a) < tostring(b) end)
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

local function SniperStop(why)
  local sn = ns.sniper
  if sn.active then
    sn.active = false
    if why then Print("sniper stopped: " .. why) end
  end
  ns.Refresh()
end
ns.SniperStop = SniperStop

local function SniperStep()
  local sn = ns.sniper
  if not sn.active then return end
  if not ns.ahOpen then SniperStop("auction house closed.") return end
  -- don't fight the player's own searches, and respect the AH's message throttle
  local busy = (Now() - (ns.lastManualSearch or 0) < 20) or ns.scan.state ~= "idle"
  if not busy and C_AuctionHouse.IsThrottledMessageSystemReady then
    local ok, ready = pcall(C_AuctionHouse.IsThrottledMessageSystemReady)
    if ok and ready == false then busy = true end
  end
  if busy then sn.status = "paused (you're searching)" C_Timer.After(1, SniperStep) ns.RefreshSoon() return end
  if #sn.queue == 0 then sn.queue = SniperTargets() sn.pos = 0 end
  if #sn.queue == 0 then
    SniperStop("no items to search yet. Scan first, or watch items with the star.")
    return
  end
  sn.pos = sn.pos % #sn.queue + 1
  local key = sn.queue[sn.pos]
  local id = ns.ItemIDOf(key)
  local name = id and C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(id)
  if name then
    local ok = pcall(C_AuctionHouse.SendBrowseQuery, {
      searchString = name, minLevel = 0, maxLevel = 0, filters = {}, itemClassFilters = {},
      sorts = { { sortOrder = Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0, reverseSort = false } },
    })
    if not ok then SniperStop("this client refused automatic searches. Use the rows' Find instead.") return end
    sn.current, sn.status = name, nil
  elseif id and C_Item and C_Item.RequestLoadItemDataByID then
    C_Item.RequestLoadItemDataByID(id)
  end
  ns.RefreshSoon()
  C_Timer.After(3, SniperStep)
end

function ns.ToggleSniper()
  local sn = ns.sniper
  if sn.active then SniperStop() return end
  if not ns.ahOpen then Print("open the auction house first.") return end
  sn.active, sn.queue = true, SniperTargets()
  Print(("sniper on: searching %d items in a loop (watched first), one every 3 s. New deals beep. It pauses while you search."):format(#sn.queue))
  SniperStep()
end

function ns.ToggleWatch(id)
  if ForeverHoursDB.watch[id] then ForeverHoursDB.watch[id] = nil else ForeverHoursDB.watch[id] = true end
  ns.sniper.queue = {}
  return ForeverHoursDB.watch[id]
end

-- Put an item in the AH search box and search (you buy with your own click).
function ns.SearchAH(key)
  local id = ns.ItemIDOf(key)
  local name = id and C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(id)
  if not name then Print("item not loaded yet, try again in a second.") return end
  if not ns.ahOpen then Print("open the auction house to search for " .. name .. ".") return end
  local bar = AuctionHouseFrame and AuctionHouseFrame.SearchBar
  local ok = bar and pcall(function()
    if AuctionHouseFrame.SetDisplayMode and AuctionHouseFrameDisplayMode then
      AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
    end
    bar:SetSearchText(name)
    bar:StartSearch()
    ns.lastManualSearch = Now()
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
        local key = ns.KeyFromLink(info.hyperlink) or info.itemID
        local e = byId[key]
        if not e then
          e = { id = key, count = 0, vendor = ns.VendorPrice(key) or 0 }
          byId[key] = e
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
    local bar = AuctionHouseFrame and AuctionHouseFrame.SearchBar
    if bar and not ns.hookedSearch and hooksecurefunc and bar.StartSearch then
      hooksecurefunc(bar, "StartSearch", function() ns.lastManualSearch = Now() end)
      ns.hookedSearch = true
    end
    if ns.OnAHShow then ns.OnAHShow() end
    ns.Store()
    ns.Invalidate()
    if ns.Setting("openWithAH") then ns.Show() else ns.Refresh() end
  elseif event == "AUCTION_HOUSE_CLOSED" then
    ns.ahOpen = false
    ns.SniperStop()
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
