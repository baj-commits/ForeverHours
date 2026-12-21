-- ForeverHours: the full auction house scan. Created by Baj.
-- Blizzard allows one per 15 minutes per account. Reading and saving it is one background job that uses
-- a few milliseconds per frame.
local _, ns = ...

local floor, max, min = math.floor, math.max, math.min
local Now, Print = ns.Now, ns.Print
local COOLDOWN = 15 * 60

-- state: "idle", "waiting" (asked, nothing back yet), "reading" or "saving"
local scan = { state = "idle", done = 0, total = 0 }
ns.scan = scan

function ns.ScanCooldown()
  return min(COOLDOWN, max(0, COOLDOWN - (Now() - (ForeverHoursDB.lastReplicate or 0))))
end

local function SetState(state, label, total)
  scan.state, scan.label, scan.total, scan.done = state, label, total or 0, 0
  if ns.OnScanState then ns.OnScanState() end
end

-- Sorted cheapest first, listings at the same price added together.
local function Ladder(list)
  table.sort(list, function(a, b) return a[1] < b[1] end)
  local n = 1
  for i = 2, #list do
    if list[i][1] == list[n][1] then list[n][2] = list[n][2] + list[i][2]
    else n = n + 1 list[n] = list[i] end
  end
  for i = #list, n + 1, -1 do list[i] = nil end
  return list
end

-------------------------------------------------------------------- reading the rows
-- Returns units = { [key] = { {unitPrice, qty}, ... } }, your own auctions, and items to leave out; nil if
-- the auction house was closed.
local function ReadRows(st, pause)
  local total = C_AuctionHouse.GetNumReplicateItems() or 0
  local units, mine, pending, skip = {}, {}, {}, {}
  SetState("reading", "Reading", total)
  local GetInfo, GetLink = C_AuctionHouse.GetReplicateItemInfo, C_AuctionHouse.GetReplicateItemLink
  local mayVary = {}   -- itemID -> could have a random suffix, so its link is worth reading

  local function readRow(i)   -- false, itemID: not fully loaded yet
    -- name, texture, count, qualityID, usable, level, levelType, minBid, minIncrement,
    -- buyoutPrice, bidAmount, highBidder, bidderFullName, owner, ownerFullName, saleStatus, itemID, hasAllInfo
    local _, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, itemID, hasAllInfo = GetInfo(i)
    if not itemID then return true end
    if hasAllInfo == false then
      if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
      return false, itemID
    end
    if count and count > 0 and buyout and buyout > 0 then
      local key = itemID
      if mayVary[itemID] == nil then mayVary[itemID] = ns.MayVary(itemID) end
      if mayVary[itemID] and GetLink then
        local link = GetLink(i)
        key = ns.KeyFromLink(link)
        if not key then return false, itemID end   -- without its link we can't tell which suffix it is
        if type(key) == "string" and not st.house.names[key] then st.house.names[key] = link:match("%[(.-)%]") end
      end
      if ns.IsMyName(owner) then
        mine[#mine + 1] = { key = key, unit = floor(buyout / count), qty = count }
      else
        local l = units[key]
        if not l then l = {} units[key] = l end
        l[#l + 1] = { floor(buyout / count), count }
      end
    end
    return true
  end

  for i = 0, total - 1 do
    if not ns.ahOpen then return nil end
    local ok, itemID = readRow(i)
    if not ok then pending[#pending + 1] = { i = i, id = itemID } end
    scan.done = i + 1
    if i % 8 == 0 then pause() end
  end
  -- rows that weren't loaded get up to three more tries, a second apart; the rest are left out of
  -- prices and out of the sales count for this scan
  for _ = 1, 3 do
    if #pending == 0 then break end
    ns.JobWait(1)
    local still = {}
    for _, p in ipairs(pending) do
      if not ns.ahOpen then return nil end
      if not readRow(p.i) then still[#still + 1] = p end
      pause()
    end
    pending = still
  end
  for _, p in ipairs(pending) do skip[p.id] = true end
  return units, mine, skip
end

-------------------------------------------------------------------- saving
-- A suffix may have been learned while the rows were being read: put rows filed under both names together.
local function Merge(units, mine, names)
  local out = {}
  for key, list in pairs(units) do
    local canon = ns.Canon(key)
    local have = out[canon]
    if have then for i = 1, #list do have[#have + 1] = list[i] end
    else out[canon] = list end
    if canon ~= key then names[canon] = names[canon] or names[key] end
  end
  for _, a in ipairs(mine) do a.key = ns.Canon(a.key) end
  return out
end

-- Until 1.3.0 a full scan filed every suffix of an item under the plain item. Now that this scan has seen
-- it with suffixes only, that old record is known to be a mix: stop using it, and move your star.
local function RetireMixes(units, house)
  local watch, starred, found = ForeverHoursDB.watch, {}, false
  for key in pairs(units) do
    local id = type(key) == "string" and ns.ItemIDOf(key)
    if id and not units[id] then
      if house.items[id] then
        house.mixed = house.mixed or {}
        house.mixed[id] = true
      end
      if watch[id] then starred[#starred + 1] = key end
    end
  end
  for _, key in ipairs(starred) do watch[key], found = true, true end
  for _, key in ipairs(starred) do watch[ns.ItemIDOf(key)] = nil end
  if found then ns.Changed("watch") end
end

-- Everything has been read by now, so this carries on even if you close the auction house or walk to
-- another one: st is the store of the house that was scanned.
local function SaveRows(units, skip, ts, st, ctx, pause)
  local ids = {}
  for key in pairs(units) do ids[#ids + 1] = key end
  SetState("saving", "Saving", #ids)
  RetireMixes(units, st.house)
  local floorP = ns.Setting("recordFloor")
  local pass = st:ScanBegin(ts)
  local here = st == ns.Store()   -- still at this auction house?
  local oldLadder, oldAt = ns.ladder, ns.ladderAt
  local ladders, at, deals, n = {}, {}, 0, 0
  for i = 1, #ids do
    local key = ids[i]
    local list = Ladder(units[key])
    local lowest, market, qty = ns.Market(list)
    local skipped = skip[ns.ItemIDOf(key)]
    ladders[key], at[key] = list, ts
    here = here and st == ns.Store()
    if lowest >= floorP or st:Head(key) then
      if not skipped then
        local left
        if here and pass.counting and oldAt[key] == pass.prev then left = ns.Vanished(oldLadder[key], list) end
        st:ScanItem(pass, key, qty, left)
      end
      if lowest >= floorP then st:Observe(key, ts, lowest, market, qty) end
    end
    n = n + 1
    if here then
      if ns.live[key] and ns.live[key].ts <= ts then ns.live[key] = nil end
      local units2 = {}
      for j = 1, #list do units2[j] = list[j] end
      local d = ns.DealFor(key, units2, ns.StatsOr(st:Stats(key, ts), ctx, key), ctx, ns.VendorPrice(key), "full scan", ts, list)
      if d then ns.AddDeal(d) deals = deals + 1
      elseif ns.deals[key] and ns.deals[key].ts <= ts then ns.deals[key] = nil end
    end
    st:Save(key)
    scan.done = i
    pause()
  end
  -- items the last scan saw and this one didn't
  if pass.counting then
    local keys = st:Keys()
    for i = 1, #keys do
      if not ladders[keys[i]] and not skip[ns.ItemIDOf(keys[i])] then st:ScanMissing(pass, keys[i]) end
      if i % 4 == 0 then pause() end
    end
  end
  st:ScanEnd(pass)
  if st == ns.Store() then
    -- the new listings replace the old, except items you searched since the scan
    for key, seen in pairs(ns.ladderAt) do
      if seen > ts then ladders[key], at[key] = ns.ladder[key], seen end
    end
    ns.ladder, ns.ladderAt = ladders, at
    -- anything else seen before the scan is gone (unless the scan couldn't read it)
    for _, t in ipairs({ ns.live, ns.deals }) do
      for key, v in pairs(t) do
        if v.ts <= ts and not ladders[key] and not skip[ns.ItemIDOf(key)] then t[key] = nil end
      end
    end
  end
  return n, deals
end

local function Run(pause)
  local ts, st = scan.startedAt, ns.Store()
  local houseName = ns.HouseName()
  ns.JobWait(0.5)
  local units, mine, skip = ReadRows(st, pause)
  if not units then
    Print("scan interrupted (auction house closed) - nothing saved.")
  elseif not next(units) then
    Print("the scan returned no auctions - nothing saved. Try again in 15 minutes.")
  else
    while ns.JobRunning("suffixes") do ns.JobWait(0.1) end   -- it is moving records this will add to
    units = Merge(units, mine, st.house.names)
    if st == ns.Store() then ns.mine, ns.mineTs = mine, ts end
    local n, deals = SaveRows(units, skip, ts, st, ns.Context(), pause)
    Print(("scan saved: %d items at %s%s. Scan again in 15 min, and at other times of day, to learn more.")
      :format(n, houseName, deals > 0 and (" - " .. ns.Theme.Color("good", deals .. " deals") .. " on the Deals tab") or ""))
    ns.Changed("scan", "deals", "prices", "mine")
  end
  SetState("idle")
end

-------------------------------------------------------------------- starting and stopping
function ns.StartScan()
  if not (C_AuctionHouse and C_AuctionHouse.ReplicateItems) then Print("this client has no full-scan API.") return end
  if not ns.ahOpen then Print("open the auction house first.") return end
  if scan.state ~= "idle" then return end
  local cd = ns.ScanCooldown()
  if cd > 0 then
    Print(("Blizzard allows one full scan per 15 minutes per account. Next in %d:%02d."):format(floor(cd / 60), cd % 60))
    return
  end
  local startedAt = Now()
  scan.startedAt, ForeverHoursDB.lastReplicate = startedAt, startedAt
  SetState("waiting")
  C_AuctionHouse.ReplicateItems()
  C_Timer.After(45, function()
    if scan.state == "waiting" and scan.startedAt == startedAt then
      SetState("idle")
      Print("the server sent no scan data (probably throttled). Try again in 15 minutes.")
    end
  end)
end

-- The scan's rows are ready. If you didn't ask for them, another addon did: learn from them too.
function ns.OnReplicateList()
  if scan.state == "idle" and ns.ahOpen then
    if ns.ScanCooldown() > 0 then return end
    scan.startedAt, ForeverHoursDB.lastReplicate = Now(), Now()
    Print("another addon started a full scan - learning from it too.")
  elseif scan.state ~= "waiting" then
    return
  end
  SetState("reading", "Reading")
  ns.Job("scan", Run, function() SetState("idle") end)
end

function ns.ScanAHClosed()
  if scan.state == "waiting" then
    SetState("idle")
    Print("scan stopped: the auction house was closed.")
  end
end

-- Logging out while a finished scan is still being saved: save the rest now.
function ns.FinishScan()
  if scan.state == "saving" then ns.FinishJob("scan") end
end
