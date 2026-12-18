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
  advanced = false,   -- show the Flip tab and the settings in Help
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

-- Ruleset of the character you're on, from the game's own rules (ids as fallback if a name is missing).
local function Ruleset()
  if not (C_GameRules and C_GameRules.IsGameRuleActive) then return "Normal", false end
  local R = (Enum and Enum.GameRule) or {}
  local function On(rule)
    if not rule then return false end
    local ok, v = pcall(C_GameRules.IsGameRuleActive, rule)
    return ok and v == true
  end
  if On(R.HardcoreRuleset or 10) then return "Hardcore", true end
  local pvp, rp = On(R.PvPRuleset or 213), On(R.RPRuleset or 214)
  if pvp and rp then return "RP-PvP", true end
  if pvp then return "PvP", true end
  if rp then return "RP", true end
  return "Normal", true
end
ns.Ruleset = Ruleset

-- Blackwater: the auctioneer you're talking to has no faction (goblins). Zone names as a fallback.
local function AtNeutralAH()
  if UnitExists and UnitExists("npc") then
    local f = UnitFactionGroup("npc")
    return f ~= "Alliance" and f ~= "Horde"
  end
  local zone = GetZoneText and GetZoneText() or ""
  local sub = GetSubZoneText and GetSubZoneText() or ""
  return NEUTRAL_ZONES[zone] or NEUTRAL_ZONES[sub] or false
end

-- Region, ruleset and faction of the character you're on. Re-checked at login and every AH visit.
function ns.Detect()
  local rules, known = Ruleset()
  ns.rules, ns.rulesKnown = rules, known
  ns.region = REGIONS[GetCurrentRegion and GetCurrentRegion() or 0] or "US"
  ns.faction = UnitFactionGroup("player") or "Alliance"
end

function ns.HouseKey()
  if not ns.rules then ns.Detect() end
  local side = ns.neutral and "Blackwater" or ns.faction
  return ("%s-%s-%s"):format(ns.region, ns.rules, side)
end

function ns.HouseName()
  if not ns.rules then ns.Detect() end
  return ("%s AH · %s %s"):format(ns.neutral and "Blackwater" or ns.faction, ns.region, ns.rules)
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
  if store then
    store:Flush()
    ns.live, ns.ladder, ns.deals, ns.mine = {}, {}, {}, {}
    if ns.CancelStatsJob then ns.CancelStatsJob() end
  end
  ForeverHoursDB.houses[key] = ForeverHoursDB.houses[key] or {}
  store, storeKey = ns.OpenStore(ForeverHoursDB.houses[key]), key
  store:Prune(Now())
  ns.Invalidate()
  return store
end

function ns.ResetStore()
  store, storeKey = nil, nil
  ns.live, ns.ladder, ns.deals, ns.mine = {}, {}, {}, {}
  ns.CancelStatsJob()
end

-- Statistics for every item are worked out a slice at a time (1,000 items per frame) so a big
-- auction house never freezes the game; until a pass finishes, the previous results are shown.
local statsCache, lastStats, lastStatsKey, job
ns.version = 0
function ns.Invalidate()
  statsCache = nil
  ns.version = ns.version + 1
  if job then job.stale = true end
end

-- Refresh just a few items in the current results (browsing), instead of recomputing everything.
function ns.UpdateStats(ids, now)
  local st = ns.Store()
  local target = statsCache or (lastStatsKey == storeKey and lastStats)
  if not target then ns.Invalidate() return end
  for id in pairs(ids) do target[id] = st:Stats(id, now) end
  ns.version = ns.version + 1
end

function ns.CancelStatsJob()
  job, ns.crunching, statsCache, lastStats, lastStatsKey = nil, false, nil, nil, nil
end

local function StartStatsJob()
  local st, now = ns.Store(), Now()
  local keys = st:Keys()
  local key = storeKey
  job = { stale = false }
  local myJob, out, i = job, {}, 0
  ns.crunching = true
  local function step()
    if job ~= myJob or key ~= storeKey then return end
    local stop = math.min(#keys, i + 1000)
    while i < stop do
      i = i + 1
      local s = st:Stats(keys[i], now)
      if s then out[keys[i]] = s end
    end
    if i < #keys then C_Timer.After(0, step) return end
    job, ns.crunching = nil, false
    lastStats, lastStatsKey = out, key
    if not myJob.stale then statsCache = out end
    ns.version = ns.version + 1
    ns.RefreshSoon()
  end
  step()
end

function ns.GetStats()
  if statsCache then return statsCache end
  if not job then StartStatsJob() end
  return statsCache or (lastStatsKey == storeKey and lastStats) or {}
end

function ns.Context()
  local hasTurnover = ns.Store():Summary(Now()).turnReady
  return {
    now = Now(), lookahead = ns.Setting("lookahead"), buyPct = ns.Setting("buyPct"),
    dealPct = ns.Setting("dealPct"), flipPct = ns.Setting("flipPct"), cutPct = ns.CutPct(),
    minPrice = ns.Setting("minPrice"), minTurn = ns.Setting("minTurn"), live = ns.live,
    hasTurnover = hasTurnover, deposit = ns.Deposit,
    ladder = (ns.ladderTs and Now() - ns.ladderTs <= 3600) and ns.ladder or nil,
  }
end

-------------------------------------------------------------------- item keys
-- Random-suffix gear ("of the Eagle") is a different market from "of the Monkey", so such items are
-- keyed "itemID:suffixID"; everything else by its plain itemID.
function ns.ItemIDOf(key)
  if type(key) == "number" then return key end
  return tonumber(tostring(key):match("^(%d+)"))
end

-- Item links and browse results may give the same suffix with different signs; use the absolute value.
local function MakeKey(id, suffix)
  suffix = tonumber(suffix)
  if suffix and suffix ~= 0 then return id .. ":" .. math.abs(suffix) end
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
  local ck = ns.HouseKey() .. "|" .. tostring(key)
  local v = depCache[ck]
  if v then return v end
  local id = ns.ItemIDOf(key)
  if C_AuctionHouse and C_AuctionHouse.CalculateCommodityDeposit and id then
    local ok, d = pcall(C_AuctionHouse.CalculateCommodityDeposit, id, 2, 1)
    if ok and type(d) == "number" and d >= 0 then v = d end
  end
  local fromGame = v ~= nil
  local vendor = ns.VendorPrice(key)
  if not v then
    v = math.floor((vendor or 0) * 0.15 * (ns.HouseKey():find("Blackwater", 1, true) and 5 or 1))
  end
  if fromGame or (ns.ahOpen and vendor) then depCache[ck] = v end
  return v
end

-------------------------------------------------------------------- deals
ns.live = {}    -- key -> {price = lowest, ts}   (this session)
ns.ladder = {}  -- key -> { {unitPrice, qty}, ... } other players' listings from the latest full scan
ns.mine = {}    -- your own active auctions: { {key=, unit=, qty=}, ... }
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
  local touched = {}
  for _, r in ipairs(results) do
    local id = ns.KeyFromItemKey(r.itemKey)
    local price = r.minPrice
    -- skip results that include your own listing: its lowest price may be yours
    if id and price and price >= floorP and not r.containsOwnerItem then
      ns.live[id] = { price = price, ts = now }
      st:Observe(id, now, price, nil, nil)
      AddDeal(ns.DealFor(id, { { price } }, st:Stats(id, now), ctx, ns.VendorPrice(id), "AH browse", now), ns.sniper.active)
      touched[id] = true
      n = n + 1
    end
  end
  if n > 0 then ns.UpdateStats(touched, now) ns.RefreshSoon() end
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
  ns.ladder, ns.ladderTs = {}, ts
  local ctx = ns.Context()
  local deals = 0
  Chunked(ids, 800, function(id)
    if st ~= ns.Store() then return end
    local list = units[id]
    local lowest, market, qty = ns.Market(list)
    ns.ladder[id] = list
    if qty > 0 then seenQty[id] = qty end
    if qty > 0 and lowest >= floorP then
      st:Observe(id, ts, lowest, market, qty)
      ns.live[id] = { price = lowest, ts = ts }
    end
    local d = ns.DealFor(id, list, st:Stats(id, ts), ctx, ns.VendorPrice(id), "full scan", ts, list)
    if d then AddDeal(d) deals = deals + 1 end
  end, function()
    scan.state = "idle"
    if st ~= ns.Store() then Print("auction house changed during the scan - nothing saved.") ns.Refresh() return end
    st:FullScanDone(ts, seenQty)
    st:Flush()
    ns.Invalidate()
    local n = 0
    for _ in pairs(seenQty) do n = n + 1 end
    Print(("scan saved: %d items at %s%s. Scan again in 15 min, and at other times of day, to learn more.")
      :format(n, ns.HouseName(), deals > 0 and (" - |cff5fd38d" .. deals .. " deals|r on the Deals tab") or ""))
    ns.Refresh()
  end)
end

local function ReadReplicate()
  local total = C_AuctionHouse.GetNumReplicateItems() or 0
  local idx = {}
  for i = 0, total - 1 do idx[#idx + 1] = i end
  local units, ts, mine, aborted = {}, scan.startedAt, {}, false
  local names = ns.Store().house.names
  scan.state, scan.total, scan.done, scan.label = "reading", total, 0, "Reading"
  Chunked(idx, 1500, function(i)
    -- name, texture, count, qualityID, usable, level, levelType, minBid, minIncrement,
    -- buyoutPrice, bidAmount, highBidder, bidderFullName, owner, ownerFullName, saleStatus, itemID, hasAllInfo
    if not ns.ahOpen then aborted = true return end
    local _, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, itemID = C_AuctionHouse.GetReplicateItemInfo(i)
    if itemID and count and count > 0 and buyout and buyout > 0 then
      local key = itemID
      local link = C_AuctionHouse.GetReplicateItemLink and C_AuctionHouse.GetReplicateItemLink(i)
      if link then
        key = ns.KeyFromLink(link) or itemID
        if type(key) == "string" and not names[key] then names[key] = link:match("%[(.-)%]") end
      end
      if owner and owner ~= "" then
        -- the game only names the seller for YOUR auctions: keep them out of the market
        mine[#mine + 1] = { key = key, unit = floor(buyout / count), qty = count }
      else
        local l = units[key]
        if not l then l = {}; units[key] = l end
        l[#l + 1] = { floor(buyout / count), count }
      end
    end
  end, function()
    if aborted then
      scan.state = "idle"
      Print("scan interrupted (auction house closed) - nothing saved.")
      ns.Refresh()
    elseif total == 0 or not next(units) then
      scan.state = "idle"
      Print("the scan returned no auctions - nothing saved. Try again in 15 minutes.")
      ns.Refresh()
    else
      -- sanity check: if most auctions came back "owned", the seller field isn't what we expect
      if #mine > 20 and #mine > total * 0.5 then
        for _, a in ipairs(mine) do
          local l = units[a.key] or {}
          units[a.key] = l
          l[#l + 1] = { a.unit, a.qty }
        end
        mine = {}
      end
      ns.mine, ns.mineTs = mine, ts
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
-- Searches a list of items one after another (one search every 3 s) while the AH is open.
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

local function SniperStep(gen)
  local sn = ns.sniper
  if not sn.active or gen ~= sn.gen then return end
  if not ns.ahOpen then SniperStop("auction house closed.") return end
  -- don't fight the player's own searches, and respect the AH's message throttle
  local busy = (Now() - (ns.lastManualSearch or 0) < 20) or ns.scan.state ~= "idle"
  -- only search while the AH shows its normal browse list (not while you're in an item, buying or selling)
  local ah = AuctionHouseFrame
  if not busy and ah and ah.GetDisplayMode and AuctionHouseFrameDisplayMode then
    local ok, mode = pcall(ah.GetDisplayMode, ah)
    if ok and mode and mode ~= AuctionHouseFrameDisplayMode.Buy then busy = true end
  end
  if not busy and C_AuctionHouse.IsThrottledMessageSystemReady then
    local ok, ready = pcall(C_AuctionHouse.IsThrottledMessageSystemReady)
    if ok and ready == false then busy = true end
  end
  if busy then sn.status = "paused while you use the AH" C_Timer.After(1, function() SniperStep(gen) end) ns.RefreshSoon() return end
  if #sn.queue == 0 then sn.queue = SniperTargets() sn.pos = 0 end
  if #sn.queue == 0 and ns.crunching and (sn.waits or 0) < 15 then
    sn.waits = (sn.waits or 0) + 1
    sn.status = "getting ready..."
    C_Timer.After(1, function() SniperStep(gen) end)
    return
  end
  if #sn.queue == 0 then
    SniperStop("no items to search yet. Scan first, or watch items with the star.")
    return
  end
  sn.pos = sn.pos % #sn.queue + 1
  local key = sn.queue[sn.pos]
  local id = ns.ItemIDOf(key)
  local name = id and C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(id)
  if name then
    ns.sniperQuerying = true
    local ok = pcall(C_AuctionHouse.SendBrowseQuery, {
      searchString = name, minLevel = 0, maxLevel = 0, filters = {}, itemClassFilters = {},
      sorts = { { sortOrder = Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0, reverseSort = false } },
    })
    ns.sniperQuerying = false
    if not ok then SniperStop("this client refused automatic searches. Use the rows' Find instead.") return end
    sn.current, sn.status = name, nil
  elseif id and C_Item and C_Item.RequestLoadItemDataByID then
    C_Item.RequestLoadItemDataByID(id)
  end
  ns.RefreshSoon()
  C_Timer.After(3, function() SniperStep(gen) end)
end

function ns.ToggleSniper()
  local sn = ns.sniper
  if sn.active then SniperStop() return end
  if not ns.ahOpen then Print("open the auction house first.") return end
  sn.active, sn.queue, sn.waits = true, SniperTargets(), 0
  sn.gen = (sn.gen or 0) + 1
  Print("sniper on: it searches your starred items first, then valuable ones, one every 3 s. "
    .. "Your AH list will change as it searches; it pauses while you use the AH. New deals beep.")
  SniperStep(sn.gen)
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
  "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "REPLICATE_ITEM_LIST_UPDATE", "BAG_UPDATE_DELAYED",
  "OWNED_AUCTIONS_UPDATED", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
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
    ns.Detect()
    local sum = ns.Store():Summary(Now())
    if sum.hours == 0 then
      Print("type |cff4fc3f7/fh|r to open. Open the auction house and press Scan to start learning prices. |cff8a93a3(created by Baj)|r")
    end
  elseif event == "PLAYER_LOGOUT" then
    if store then store:Flush() end
  elseif event == "AUCTION_HOUSE_SHOW" then
    ns.ahOpen = true
    ns.Detect()
    ns.neutral = AtNeutralAH()
    if C_AuctionHouse.QueryOwnedAuctions then pcall(C_AuctionHouse.QueryOwnedAuctions, {}) end
    if not ns.hookedSendSearch and hooksecurefunc then
      if C_AuctionHouse.SendSearchQuery then
        hooksecurefunc(C_AuctionHouse, "SendSearchQuery", function() ns.lastManualSearch = Now() end)
      end
      if C_AuctionHouse.SendBrowseQuery then   -- your own category browsing (not the sniper's)
        hooksecurefunc(C_AuctionHouse, "SendBrowseQuery", function()
          if not ns.sniperQuerying then ns.lastManualSearch = Now() end
        end)
      end
      ns.hookedSendSearch = true
    end
    local bar = AuctionHouseFrame and AuctionHouseFrame.SearchBar
    if bar and not ns.hookedSearch and hooksecurefunc and bar.StartSearch then
      hooksecurefunc(bar, "StartSearch", function() ns.lastManualSearch = Now() end)
      ns.hookedSearch = true
    end
    ns.Store()
    ns.Invalidate()
    if ns.OnAHShow then ns.OnAHShow() end
    if ns.Setting("openWithAH") then ns.Show() else ns.Refresh() end
  elseif event == "AUCTION_HOUSE_CLOSED" then
    ns.ahOpen = false
    ns.SniperStop()
    if store then store:Flush() end
    -- back to your own faction's prices once you walk away from Blackwater
    if ns.neutral then ns.neutral = false ns.Store() end
    ns.Invalidate()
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
  elseif event == "OWNED_AUCTIONS_UPDATED" then
    local list = {}
    local n = C_AuctionHouse.GetNumOwnedAuctions and C_AuctionHouse.GetNumOwnedAuctions() or 0
    for i = 1, n do
      local a = C_AuctionHouse.GetOwnedAuctionInfo(i)
      local active = a and (a.status == 0 or (Enum.AuctionStatus and a.status == Enum.AuctionStatus.Active))
      if active and a.buyoutAmount and a.quantity and a.quantity > 0 then
        local key = (a.itemLink and ns.KeyFromLink(a.itemLink)) or ns.KeyFromItemKey(a.itemKey)
        if key then
          -- buyoutAmount may be per stack or per unit (commodities); pick whichever fits known prices
          local unit = floor(a.buyoutAmount / a.quantity)
          local s = ns.Store():Stats(key, Now())
          if a.quantity > 1 and s then
            local ref = ns.RefPrice(s)
            local function off(u) return math.abs(math.log(math.max(u, 1) / math.max(ref, 1))) end
            if off(a.buyoutAmount) < off(unit) then unit = a.buyoutAmount end
          end
          list[#list + 1] = { key = key, unit = unit, qty = a.quantity }
        end
      end
    end
    ns.mine, ns.mineTs = list, Now()
    ns.version = ns.version + 1
    ns.RefreshSoon()
  elseif (event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN") and arg1 == ADDON then
    ns.SniperStop("the game blocked automatic searches. Use Find on each row instead.")
  elseif event == "BAG_UPDATE_DELAYED" then
    ns.version = ns.version + 1
    ns.RefreshSoon()
  end
end)
