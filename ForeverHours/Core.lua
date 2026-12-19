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
  auctionator = true, -- use Auctionator's saved prices for items ForeverHours hasn't seen enough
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
-- A per-character ruleset override (/fh house) wins over detection, in case the game reports it wrong.
local function CharKey()
  local name, realm = UnitFullName and UnitFullName("player")
  return (name or UnitName("player") or "?") .. "-" .. (realm or (GetRealmName and GetRealmName()) or "")
end
ns.CharKey = CharKey

function ns.Detect()
  local rules, known = Ruleset()
  local override = ForeverHoursDB and ForeverHoursDB.rulesOverride and ForeverHoursDB.rulesOverride[CharKey()]
  ns.rules, ns.rulesKnown, ns.rulesOverridden = override or rules, known, override ~= nil
  local rid = GetCurrentRegion and GetCurrentRegion() or 0
  ns.region = REGIONS[rid] or ("Region" .. rid)
  ns.faction = UnitFactionGroup("player") or "Alliance"
end

-- Names of your characters on this account, so the full scan can tell your auctions from others'.
function ns.IsMyName(owner)
  if not owner or owner == "" then return false end
  local base = owner:match("^([^%-]+)") or owner
  if base == UnitName("player") then return true end
  return ForeverHoursDB.alts and ForeverHoursDB.alts[base] or false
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
    store:Evict()
    if ns.ClearExternal then ns.ClearExternal() end
    ns.live, ns.ladder, ns.ladderAt, ns.deals, ns.mine = {}, {}, {}, {}, {}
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
  ns.live, ns.ladder, ns.ladderAt, ns.deals, ns.mine = {}, {}, {}, {}, {}
  ns.CancelStatsJob()
end

-- Prune every saved auction house once per session, not only the one you're at.
function ns.PruneAll()
  local now = Now()
  for key, house in pairs(ForeverHoursDB.houses) do
    if key ~= storeKey then
      local st = ns.OpenStore(house)
      st:Prune(now)
      if not next(house.items) and not next(house.hours) then ForeverHoursDB.houses[key] = nil end
    end
  end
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
    st:Evict()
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

-- Other players' listings of an item, from a full scan or an item search, if under an hour old.
function ns.LadderFor(key)
  local at = ns.ladderAt[key]
  if at and Now() - at <= 3600 then return ns.ladder[key] end
end
local ladderProxy = setmetatable({}, { __index = function(_, k) return ns.LadderFor(k) end })

-- Drop listing data that's too old to use.
function ns.CleanLadders()
  local now = Now()
  for k, at in pairs(ns.ladderAt) do
    if now - at > 3600 then ns.ladder[k], ns.ladderAt[k] = nil, nil end
  end
end

-- Trade goods (cloth, herbs, ore, leather, meat...) are what "worth gathering" means.
local function IsGatherable(key)
  local id = ns.ItemIDOf(key)
  if not (id and C_Item and C_Item.GetItemInfoInstant) then return true end
  local classID = select(6, C_Item.GetItemInfoInstant(id))
  return classID == nil or classID == 7
end

-------------------------------------------------------------------- outside prices (Auctionator)
-- If Auctionator is installed, its saved prices stand in for items ForeverHours hasn't seen enough
-- yet. Auctionator keeps the latest lowest price per item from its scans, and the day it last saw it.
-- On Forever it keeps one price list per ruleset and faction, like ForeverHours, but no separate one
-- for the neutral Blackwater AH. So: plain items only (random-suffix gear is keyed differently), not
-- at Blackwater, and only prices seen in the last few days (ns.EXT_MAX_AGE).
-- Caveat: prices from an Auctionator scan done AT Blackwater are filed under your faction.
local extCache, extCacheAt, extHooked = {}, 0, false

-- Forget cached outside prices (Auctionator's prices changed, setting toggled, or you changed AH).
function ns.ClearExternal() extCache, extCacheAt = {}, 0 end

function ns.ExternalPrice(key)
  if not ns.Setting("auctionator") or ns.neutral or type(key) ~= "number" then return nil end
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not api then return nil end
  -- Auctionator tells us when its prices change (after its scans); the timer is only a backstop
  if not extHooked then
    extHooked = true
    if type(api.RegisterForDBUpdate) == "function" then
      pcall(api.RegisterForDBUpdate, "ForeverHours", function() ns.ClearExternal() ns.RefreshSoon() end)
    end
  end
  local now = Now()
  if now - extCacheAt > 900 then extCache, extCacheAt = {}, now end
  local c = extCache[key]
  if c == nil then
    c = ns.ReadExternal(api, key, "Auctionator") or false
    extCache[key] = c
  end
  return c or nil
end

function ns.Context(sum)
  sum = sum or ns.Store():Summary(Now())
  return {
    now = Now(), lookahead = ns.Setting("lookahead"), buyPct = ns.Setting("buyPct"),
    dealPct = ns.Setting("dealPct"), flipPct = ns.Setting("flipPct"), cutPct = ns.CutPct(),
    minPrice = ns.Setting("minPrice"), minTurn = ns.Setting("minTurn"), live = ns.live,
    hasTurnover = sum.turnReady, deposit = ns.Deposit, ladder = ladderProxy, isGatherable = IsGatherable,
    external = ns.ExternalPrice,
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
    if ok and type(d) == "number" and d > 0 then v = d end   -- 0 may just mean "not a commodity"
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
ns.live = {}     -- key -> {price = lowest, ts}   (this session)
ns.ladder = {}   -- key -> { {unitPrice, qty}, ... } other players' listings (full scan or item search)
ns.ladderAt = {} -- key -> when that ladder was read
ns.mine = {}     -- your own active auctions: { {key=, unit=, qty=}, ... }
ns.deals = {}    -- key -> deal from scans/browsing (this session)
local knownDeal = {}   -- "key:priceBucket" -> time first seen, so a cheaper listing beeps again

-- True while the newest browse results come from the sniper's own search (not yours).
local function FromSniper()
  return (Now() - (ns.sniperQueryAt or 0) <= 4) and (ns.lastManualSearch or 0) < (ns.sniperQueryAt or 0)
end

local function AddDeal(d, fromSniper)
  if not d then return end
  local old = ns.deals[d.id]
  if not old or d.ts >= old.ts then ns.deals[d.id] = d end
  local bucket = d.id .. ":" .. floor(math.log(math.max(d.price, 1)) / math.log(1.05))
  if fromSniper and not knownDeal[bucket] and ns.Setting("sound") and PlaySound then
    pcall(PlaySound, SOUNDKIT and SOUNDKIT.AUCTION_WINDOW_OPEN or 5274)
  end
  knownDeal[bucket] = knownDeal[bucket] or Now()
end
ns.AddDeal = AddDeal

function ns.DealList()
  local out, now = {}, Now()
  for id, d in pairs(ns.deals) do
    if now - d.ts <= 30 * 60 then out[#out + 1] = d else ns.deals[id] = nil end
  end
  for k, t in pairs(knownDeal) do if now - t > 30 * 60 then knownDeal[k] = nil end end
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
  local sniper = FromSniper()
  local touched = {}
  for _, r in ipairs(results) do
    local id = ns.KeyFromItemKey(r.itemKey)
    local price = r.minPrice
    -- a result that includes your own listing may show YOUR price as the lowest; those items are
    -- learned from the item search instead (when you click into them)
    if id and price and price >= floorP and not r.containsOwnerItem then
      ns.live[id] = { price = price, ts = now }
      st:Observe(id, now, price, nil, nil)
      AddDeal(ns.DealFor(id, { { price } }, ns.StatsOr(st:Stats(id, now), ctx, id), ctx, ns.VendorPrice(id), "AH browse", now), sniper)
      touched[id] = true
      n = n + 1
    end
  end
  if n > 0 then ns.UpdateStats(touched, now) ns.RefreshSoon() end
end

-------------------------------------------------------------------- item / commodity search results
-- When you click into an item (or the sell window loads listings), the AH sends every listing of it,
-- marked when it's yours. That gives exact, fresh competition for the items you care about most.
local function ApplyListings(key, others, mineList, now)
  table.sort(others, function(a, b) return a[1] < b[1] end)
  ns.ladder[key], ns.ladderAt[key] = others, now
  if others[1] then ns.live[key] = { price = others[1][1], ts = now } end
  -- replace your auctions of this item with what the search just showed
  local keep = {}
  for _, a in ipairs(ns.mine) do if a.key ~= key then keep[#keep + 1] = a end end
  for _, a in ipairs(mineList) do keep[#keep + 1] = a end
  ns.mine = keep
  local st = ns.Store()
  if others[1] and others[1][1] >= ns.Setting("recordFloor") then st:Observe(key, now, others[1][1], nil, nil) end
  if others[1] then
    local units = {}
    for i, u in ipairs(others) do units[i] = { u[1], u[2] } end
    local ctx = ns.Context()
    AddDeal(ns.DealFor(key, units, ns.StatsOr(st:Stats(key, now), ctx, key), ctx, ns.VendorPrice(key), "AH search", now, others))
  end
  ns.UpdateStats({ [key] = true }, now)
  if ns.OnListingsUpdated then ns.OnListingsUpdated(key) end
  ns.RefreshSoon()
end

local function OnCommodityResults(itemID)
  if not (itemID and C_AuctionHouse.GetNumCommoditySearchResults) then return end
  local now, others, mineList = Now(), {}, {}
  for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) or 0 do
    local r = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
    if r and r.unitPrice and r.quantity and r.quantity > 0 then
      local own = r.containsOwnerItem and min(r.numOwnerItems or r.quantity, r.quantity) or 0
      if r.quantity - own > 0 then others[#others + 1] = { r.unitPrice, r.quantity - own } end
      if own > 0 then mineList[#mineList + 1] = { key = itemID, unit = r.unitPrice, qty = own } end
    end
  end
  ApplyListings(itemID, others, mineList, now)
end

local function OnItemResults(itemKey)
  if not (itemKey and C_AuctionHouse.GetNumItemSearchResults) then return end
  local now, byKey = Now(), {}
  for i = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0 do
    local r = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    -- buyoutAmount here is the per-item price (it's what Blizzard's sell window copies as "per item")
    if r and r.buyoutAmount and r.buyoutAmount > 0 then
      local key = (r.itemLink and ns.KeyFromLink(r.itemLink)) or ns.KeyFromItemKey(r.itemKey or itemKey)
      if key then
        local e = byKey[key]
        if not e then e = { others = {}, mine = {} }; byKey[key] = e end
        local q = max(1, r.quantity or 1)
        if r.containsOwnerItem then e.mine[#e.mine + 1] = { key = key, unit = r.buyoutAmount, qty = q }
        else e.others[#e.others + 1] = { r.buyoutAmount, q } end
      end
    end
  end
  for key, e in pairs(byKey) do ApplyListings(key, e.others, e.mine, now) end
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

-- Like Chunked, but over the numbers first..last without building a list.
local function ChunkedRange(first, last, perFrame, fn, done)
  local i = first - 1
  local function step()
    local stop = min(last, i + perFrame)
    while i < stop do i = i + 1; fn(i) end
    scan.done = i - first + 1
    ns.RefreshSoon()
    if i < last then C_Timer.After(0, step) else done() end
  end
  step()
end

-- Units that vanished between two scans, compared price by price (new postings at other prices
-- can't hide sales this way).
local function Vanished(old, new)
  local had, has = {}, {}
  for _, u in ipairs(old) do had[u[1]] = (had[u[1]] or 0) + u[2] end
  for _, u in ipairs(new or {}) do has[u[1]] = (has[u[1]] or 0) + u[2] end
  local gone = 0
  for p, q in pairs(had) do gone = gone + max(0, q - (has[p] or 0)) end
  return gone
end

local function ProcessScan(units, ts, skip)
  local ids = {}
  for id in pairs(units) do ids[#ids + 1] = id end
  scan.state, scan.total, scan.done, scan.label = "saving", #ids, 0, "Saving"
  local st, floorP = ns.Store(), ns.Setting("recordFloor")
  local seenQty = {}
  -- the previous full scan's listings, to see exactly what vanished since
  local prevScan = st.house.fullScans[#st.house.fullScans]
  local oldLadder, oldAt = ns.ladder, ns.ladderAt
  local canDiff = prevScan and ts - prevScan <= ns.MAX_GAP
  ns.ladder, ns.ladderAt = {}, {}
  local ctx = ns.Context()
  local deals = 0
  Chunked(ids, 800, function(id)
    if st ~= ns.Store() then return end
    local list = units[id]
    table.sort(list, function(a, b) return a[1] < b[1] end)   -- cheapest first: ladder[1] is the lowest
    local lowest, market, qty = ns.Market(list)
    ns.ladder[id], ns.ladderAt[id] = list, ts
    if qty > 0 then seenQty[id] = qty end
    if qty > 0 and lowest >= floorP then
      st:Observe(id, ts, lowest, market, qty)
      ns.live[id] = { price = lowest, ts = ts }
    end
    local d = ns.DealFor(id, list, ns.StatsOr(st:Stats(id, ts), ctx, id), ctx, ns.VendorPrice(id), "full scan", ts, list)
    if d then AddDeal(d) deals = deals + 1 end
  end, function()
    scan.state = "idle"
    if st ~= ns.Store() then Print("auction house changed during the scan - nothing saved.") ns.Refresh() return end
    local gone
    if canDiff then
      gone = {}
      for key, old in pairs(oldLadder) do
        if oldAt[key] == prevScan then gone[key] = Vanished(old, ns.ladder[key]) end
      end
    end
    st:FullScanDone(ts, seenQty, gone, skip)
    st:Flush()
    st:Evict()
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
  local units, ts, mine, aborted = {}, scan.startedAt, {}, false
  local names = ns.Store().house.names
  local pending, skip = {}, {}
  scan.state, scan.total, scan.done, scan.label = "reading", total, 0, "Reading"

  -- returns false if the row isn't fully loaded yet
  local function readRow(i)
    -- name, texture, count, qualityID, usable, level, levelType, minBid, minIncrement,
    -- buyoutPrice, bidAmount, highBidder, bidderFullName, owner, ownerFullName, saleStatus, itemID, hasAllInfo
    local _, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, itemID, hasAllInfo = C_AuctionHouse.GetReplicateItemInfo(i)
    if not itemID then return true end
    if hasAllInfo == false then
      if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
      return false, itemID
    end
    if count and count > 0 and buyout and buyout > 0 then
      local key = itemID
      local link = C_AuctionHouse.GetReplicateItemLink and C_AuctionHouse.GetReplicateItemLink(i)
      if link then
        key = ns.KeyFromLink(link) or itemID
        if type(key) == "string" and not names[key] then names[key] = link:match("%[(.-)%]") end
      end
      if ns.IsMyName(owner) then
        mine[#mine + 1] = { key = key, unit = floor(buyout / count), qty = count }
      else
        local l = units[key]
        if not l then l = {}; units[key] = l end
        l[#l + 1] = { floor(buyout / count), count }
      end
    end
    return true
  end

  local function finish()
    if aborted then
      scan.state = "idle"
      Print("scan interrupted (auction house closed) - nothing saved.")
      ns.Refresh()
    elseif total == 0 or not next(units) then
      scan.state = "idle"
      Print("the scan returned no auctions - nothing saved. Try again in 15 minutes.")
      ns.Refresh()
    else
      ns.mine, ns.mineTs = mine, ts
      ProcessScan(units, ts, skip)
    end
  end

  -- rows that weren't loaded get up to three more tries, a second apart; the rest are left out of
  -- prices and out of the sales count for this scan
  local function retry(round)
    if aborted or #pending == 0 then return finish() end
    if round > 3 then
      for _, p in ipairs(pending) do skip[p.id] = true end
      return finish()
    end
    C_Timer.After(1, function()
      if not ns.ahOpen then aborted = true return finish() end
      local still = {}
      for _, p in ipairs(pending) do
        local ok = readRow(p.i)
        if not ok then still[#still + 1] = p end
      end
      pending = still
      retry(round + 1)
    end)
  end

  ChunkedRange(0, total - 1, 1500, function(i)
    if not ns.ahOpen then aborted = true return end
    local ok, itemID = readRow(i)
    if not ok then pending[#pending + 1] = { i = i, id = itemID } end
  end, function() retry(1) end)
end

-- Another addon (or another session on the account) started a full scan: learn from it too.
function ns.OnForeignScan()
  if scan.state ~= "idle" or not ns.ahOpen then return end
  if Now() - (ForeverHoursDB.lastReplicate or 0) < 15 * 60 then return end
  ForeverHoursDB.lastReplicate = Now()
  scan.state, scan.startedAt = "reading", Now()
  Print("another addon started a full scan - learning from it too.")
  C_Timer.After(1, ReadReplicate)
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
      if not ns.DoesNotSell(s) then ranked[#ranked + 1] = { id = id, v = s.usual * max(1, s.turn or 1) } end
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
  if not ns.SniperSendNext() then SniperStop("this client refused automatic searches. Use the rows' Find instead.") return end
  ns.RefreshSoon()
  C_Timer.After(3, function() SniperStep(gen) end)
end

-- Search the next item in the sniper's list once. Returns false if the client refused.
function ns.SniperSendNext()
  local sn = ns.sniper
  if #sn.queue == 0 then sn.queue = SniperTargets() sn.pos = 0 end
  if #sn.queue == 0 then return true end
  sn.pos = sn.pos % #sn.queue + 1
  local key = sn.queue[sn.pos]
  local id = ns.ItemIDOf(key)
  local name = id and C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(id)
  if name then
    ns.sniperQuerying, ns.sniperQueryAt = true, Now()
    local ok = pcall(C_AuctionHouse.SendBrowseQuery, {
      searchString = name, minLevel = 0, maxLevel = 0, filters = {}, itemClassFilters = {},
      sorts = { { sortOrder = Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0, reverseSort = false } },
    })
    ns.sniperQuerying = false
    if not ok then return false end
    sn.current, sn.status = name, nil
  elseif id and C_Item and C_Item.RequestLoadItemDataByID then
    C_Item.RequestLoadItemDataByID(id)
  end
  return true
end

-- Key binding "ForeverHours: next sniper search": one search per key press. A key press counts as
-- your own action, so this works even where the game blocks automatic searches.
function ForeverHours_SniperStepKey()
  if not ns.ahOpen then Print("open the auction house first.") return end
  if ns.scan.state ~= "idle" then return end
  if not ns.SniperSendNext() then Print("the game refused the search.") end
  ns.RefreshSoon()
end

function ns.ToggleSniper()
  local sn = ns.sniper
  if sn.active then SniperStop() return end
  if not ns.ahOpen then Print("open the auction house first.") return end
  if ns.sniperBlocked then
    Print("the game blocked automatic searches this session. Bind a key to |cff4fc3f7ForeverHours: next sniper search|r "
      .. "(Esc > Options > Keybindings > AddOns) and press it to search one item at a time.")
    return
  end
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
  "OWNED_AUCTIONS_UPDATED", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN",
  "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED" }) do
  f:RegisterEvent(e)
end
f:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" and arg1 == ADDON then
    if ADDON ~= "ForeverHours" then
      print("|cff4fc3f7ForeverHours|r: this addon is installed in a folder called \"" .. ADDON .. "\". "
        .. "Rename it to \"ForeverHours\" (directly inside Interface\\AddOns) so your saved settings and icons stay put.")
    end
    ForeverHoursDB = ForeverHoursDB or {}
    local db = ForeverHoursDB
    db.houses = db.houses or {}
    db.settings = db.settings or {}
    db.watch = db.watch or {}
    db.alts = db.alts or {}
    db.rulesOverride = db.rulesOverride or {}
    -- migrations: each step upgrades saved data from one version to the next
    local v = db.version or 2
    if v < 3 then
      -- 1.2.2: records gain a 9th field (read either way); settings: nothing to change
      v = 3
    end
    db.version = v
  elseif event == "PLAYER_LOGIN" then
    ForeverHoursDB.alts[UnitName("player")] = true
    ns.Detect()
    local sum = ns.Store():Summary(Now())
    ns.PruneAll()
    if sum.hours == 0 then
      Print("type |cff4fc3f7/fh|r to open. Open the auction house and press Scan to start learning prices. |cff8a93a3(created by Baj)|r")
    end
  elseif event == "PLAYER_LOGOUT" then
    if store then store:Flush() end
  elseif event == "AUCTION_HOUSE_SHOW" then
    ns.ahOpen = true
    ns.Detect()
    ns.neutral = AtNeutralAH()
    if not ns.announced then
      ns.announced = true
      Print(("auction house: %s%s. Wrong? /fh house normal, pvp, rp, rppvp or hardcore."):format(ns.HouseName(),
        ns.rulesOverridden and " (set by you)" or ""))
    end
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
    ns.CleanLadders()
    if store then store:Evict() end
    ns.Invalidate()
    ns.Refresh()
  elseif event == "REPLICATE_ITEM_LIST_UPDATE" then
    if scan.state == "waiting" then
      scan.state = "reading"
      C_Timer.After(0.5, ReadReplicate)
    elseif scan.state == "idle" then
      ns.OnForeignScan()
    end
  elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    OnCommodityResults(arg1)
  elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
    OnItemResults(arg1)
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
          -- commodities report a price per unit; other items a price per auction
          local unit = floor(a.buyoutAmount / a.quantity)
          local info
          if C_AuctionHouse.GetItemKeyInfo and a.itemKey then
            local ok, ki = pcall(C_AuctionHouse.GetItemKeyInfo, a.itemKey)
            if ok then info = ki end
          end
          if info and info.isCommodity ~= nil then
            if info.isCommodity then unit = a.buyoutAmount end
          elseif a.quantity > 1 then
            -- item info not loaded yet: fall back to whichever reading fits known prices
            local s = ns.Store():Stats(key, Now())
            if s then
              local ref = ns.RefPrice(s)
              local function off(u) return math.abs(math.log(math.max(u, 1) / math.max(ref, 1))) end
              if off(a.buyoutAmount) < off(unit) then unit = a.buyoutAmount end
            end
          end
          list[#list + 1] = { key = key, unit = unit, qty = a.quantity }
        end
      end
    end
    ns.mine, ns.mineTs = list, Now()
    ns.version = ns.version + 1
    ns.RefreshSoon()
  elseif (event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN") and arg1 == ADDON then
    ns.sniperBlocked = true
    ns.SniperStop("the game blocked automatic searches. Bind a key to \"ForeverHours: next sniper search\" "
      .. "(Keybindings > AddOns) to search one item per press, or use Find on each row.")
  elseif event == "BAG_UPDATE_DELAYED" then
    ns.version = ns.version + 1
    ns.RefreshSoon()
  end
end)
