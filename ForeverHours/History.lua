-- ForeverHours: price history kept in SavedVariables, built only from your own AH scans and browsing.
-- Pure Lua (no WoW API calls) so it can be tested outside the game.
--
-- Per auction house, per item, one record:
-- Items are keyed by itemID, or "itemID:suffix" for random-suffix gear ("of the Eagle"), which is priced
-- separately. "itemID:b123" is suffix gear whose auction house suffix isn't known yet (see Items.lua).
--   b  = { [hourIndex] = lowest unit price seen in that clock hour }   hourIndex = floor(unixTime / 3600)
--        (full scans and browsing both feed this; kept 14 days)
--   m  = { ts1, market1, ts2, market2, ... }  market price from full scans (avg of cheapest 25%), last 30, 14 days
--   lt, lq, lm, lk  = time, quantity, lowest and market of the latest observation
--   d, c = units that left the AH, seconds watched (between full scans <= 2 h apart; decays by
--          calendar time with a one-week half-life)
--   lf, fq = time and quantity of the latest full scan that saw the item
--   ta = when d/c were last updated
local _, ns = ...
ns = ns or {}

local floor, sort, max, min = math.floor, table.sort, math.max, math.min
local dateFn = date or os.date

ns.WINDOW = 14 * 86400        -- history used for usual prices and hour patterns
ns.KEEP = 21 * 86400          -- records not seen for this long are dropped
ns.MIN_DAYS_PER_HOUR = 3      -- an hour of the day counts once seen on this many different days
ns.MIN_OBS_FOR_USUAL = 5      -- observations (different clock hours) before a usual price is trusted
ns.MAX_GAP = 2 * 3600         -- full scans further apart don't count toward "leaving the AH"
ns.HALF_LIFE = 7 * 86400      -- turnover memory

local function round(x) return floor(x + 0.5) end
ns.round = round

function ns.Median(t, n)
  n = n or #t
  if n == 0 then return 0 end
  local s = {}
  for i = 1, n do s[i] = t[i] end
  sort(s)
  local mid = floor(n / 2)
  if n % 2 == 1 then return s[mid + 1] end
  return floor((s[mid] + s[mid + 1] + 1) / 2)
end

-- The same without rounding; sorts t itself (for lists nothing else needs in order).
local function MedianF(t)
  local n = #t
  if n == 0 then return 1 end
  sort(t)
  local mid = floor(n / 2)
  if n % 2 == 1 then return t[mid + 1] end
  return (t[mid] + t[mid + 1]) / 2
end
ns.MedianF = MedianF

-- Your clock's offset from UTC at a moment (it changes with daylight saving).
local tzCache = {}
function ns.TzOffset(ts)
  local hour = floor(ts / 3600)
  local v = tzCache[hour]
  if v then return v end
  local l, u = dateFn("*t", hour * 3600), dateFn("!*t", hour * 3600)
  local days = l.yday - u.yday
  if days > 1 then days = -1 elseif days < -1 then days = 1 end   -- new year
  v = days * 86400 + (l.hour - u.hour) * 3600 + (l.min - u.min) * 60
  tzCache[hour] = v
  return v
end

-- Hour of the day for a past clock hour, as a UTC hour of TODAY: "18:00 on your clock" stays one hour even
-- when the clocks changed in between.
local function HourOfDay(hi, offsetNow)
  local off = tzCache[hi] or ns.TzOffset(hi * 3600)
  if off == offsetNow then return hi % 24 end
  return (hi + round((off - offsetNow) / 3600)) % 24
end

ns.SHRINK = 3   -- hour effects are pulled toward "normal" by n/(n+SHRINK), n = days seen for that hour

-- Market value like the ForeverPrices method: mean of the cheapest 25% of units, ignoring units over
-- 1.5x that first estimate. units = { {unitPrice, quantity}, ... } -> lowest, market, totalQuantity
function ns.Market(units)
  sort(units, function(a, b) return a[1] < b[1] end)
  local total = 0
  for i = 1, #units do total = total + units[i][2] end
  if total == 0 then return 0, 0, 0 end
  local want = max(1, floor(total * 0.25))
  local picked, n, sum = {}, 0, 0
  for i = 1, #units do
    local take = min(units[i][2], want - n)
    picked[#picked + 1] = { units[i][1], take }
    n, sum = n + take, sum + units[i][1] * take
    if n >= want then break end
  end
  local est = sum / n
  local kq, ks = 0, 0
  for i = 1, #picked do
    if picked[i][1] <= est * 1.5 then kq, ks = kq + picked[i][2], ks + picked[i][1] * picked[i][2] end
  end
  if kq == 0 then kq, ks = n, sum end
  return units[1][1], round(ks / kq), total
end

-------------------------------------------------------------------- encode / decode
-- "lt,lq,lm,lk,d,c,lf,fq|hourIndex=price,+delta=price,...|ts=market,+delta=market,..."
-- (after the first entry, hours and times are stored as the difference to the previous one)
local function EncodeHead(r)
  return ("%d,%d,%d,%d,%.1f,%d,%d,%d,%d"):format(r.lt, r.lq, r.lm, r.lk, r.d, floor(r.c), r.lf, r.fq, r.ta or 0)
end

function ns.Encode(r)
  local his = {}
  for hi in pairs(r.b) do his[#his + 1] = hi end
  sort(his)
  local b, prev = {}, nil
  for i, hi in ipairs(his) do
    b[i] = (prev and ("+" .. (hi - prev)) or hi) .. "=" .. r.b[hi]
    prev = hi
  end
  local m, pt = {}, nil
  for i = 1, #r.m, 2 do
    m[#m + 1] = (pt and ("+" .. (r.m[i] - pt)) or r.m[i]) .. "=" .. r.m[i + 1]
    pt = r.m[i]
  end
  return EncodeHead(r) .. "|" .. table.concat(b, ",") .. "|" .. table.concat(m, ",")
end

function ns.Decode(s)
  local head, bs, ms = s:match("^([^|]*)|([^|]*)|(.*)$")
  if not head then return nil end
  -- 9th field (ta) was added in 1.2.2; older saves have 8
  local lt, lq, lm, lk, d, c, lf, fq, ta = head:match("^(%d+),(%d+),(%d+),(%d+),([%d%.]+),(%d+),(%d+),(%d+),?(%d*)$")
  if not lt then return nil end
  local r = { lt = tonumber(lt), lq = tonumber(lq), lm = tonumber(lm), lk = tonumber(lk), d = tonumber(d),
              c = tonumber(c), lf = tonumber(lf), fq = tonumber(fq), ta = tonumber(ta) or 0, b = {}, m = {} }
  local prev
  for plus, his, v in bs:gmatch("(%+?)(%d+)=(%d+)") do
    local hi = tonumber(his)
    if plus == "+" and prev then hi = prev + hi end
    r.b[hi], prev = tonumber(v), hi
  end
  prev = nil
  for plus, tss, v in ms:gmatch("(%+?)(%d+)=(%d+)") do
    local ts = tonumber(tss)
    if plus == "+" and prev then ts = prev + ts end
    r.m[#r.m + 1] = ts; r.m[#r.m + 1] = tonumber(v)
    prev = ts
  end
  return r
end

-- Only the first part of a record (no price history): much cheaper than decoding all of it.
function ns.DecodeHead(s)
  local lt, lq, lm, lk, d, c, lf, fq, ta = s:match("^(%d+),(%d+),(%d+),(%d+),([%d%.]+),(%d+),(%d+),(%d+),?(%d*)|")
  if not lt then return nil end
  return { lt = tonumber(lt), lq = tonumber(lq), lm = tonumber(lm), lk = tonumber(lk), d = tonumber(d),
           c = tonumber(c), lf = tonumber(lf), fq = tonumber(fq), ta = tonumber(ta) or 0 }
end

local function NewRecord()
  return { lt = 0, lq = 0, lm = 0, lk = 0, d = 0, c = 0, lf = 0, fq = 0, ta = 0, b = {}, m = {} }
end

-------------------------------------------------------------------- the store for one auction house
-- house = ForeverHoursDB.houses[key] = { items = {[id] = encoded}, fullScans = {ts...}, hours = {[hourIndex] = true},
--   names = {[id] = name of a gear variant}, mixed = {[itemID] = true} }
-- mixed: records saved before 1.3.0 that lumped all suffixes of an item together. They stay saved but aren't
-- used for prices, until a scan really sees the item without a suffix.
local Store = {}
Store.__index = Store

function ns.OpenStore(house)
  house.items = house.items or {}
  house.fullScans = house.fullScans or {}
  house.hours = house.hours or {}
  house.names = house.names or {}
  return setmetatable({ house = house, cache = {}, dirty = {}, stats = {}, nstats = 0 }, Store)
end

local function Trim(r, since)
  local oldHour = floor(since / 3600)
  for hi in pairs(r.b) do if hi < oldHour then r.b[hi] = nil end end
  while #r.m >= 2 and r.m[1] < since do table.remove(r.m, 1); table.remove(r.m, 1) end
end

function Store:Get(id, create)
  local r = self.cache[id]
  if r then return r end
  local s = self.house.items[id]
  if s then
    r = ns.Decode(s)
    if r and self.pruneBefore then Trim(r, self.pruneBefore) end
  end
  if not r and create then r = NewRecord() end
  if r then self.cache[id] = r end
  return r
end

-- A record to read from, without keeping the decoded copy in memory.
function Store:Peek(id)
  local r = self.cache[id]
  if r then return r end
  local s = self.house.items[id]
  r = s and ns.Decode(s)
  if r and self.pruneBefore then Trim(r, self.pruneBefore) end
  return r or nil
end

-- The first part of a record only (don't change it; see SetHead).
function Store:Head(id)
  local r = self.cache[id]
  if r then return r end
  local s = self.house.items[id]
  return s and ns.DecodeHead(s) or nil
end

-- Every item key: saved records plus ones learned this session that aren't saved yet.
function Store:Keys()
  local keys, items, n = {}, self.house.items, 0
  for id in pairs(items) do n = n + 1; keys[n] = id end
  for id in pairs(self.cache) do if not items[id] then n = n + 1; keys[n] = id end end
  return keys
end

function Store:Touch(id)
  self.dirty[id] = true
  self.stats[id] = nil
end

-- Forget decoded copies of records that have no unsaved changes (keeps memory flat).
function Store:Evict()
  for id in pairs(self.cache) do
    if not self.dirty[id] then self.cache[id] = nil end
  end
end

-- Write one record back and forget its decoded copy (scans and browsing do this item by item).
function Store:Save(id)
  local r = self.cache[id]
  if r and self.dirty[id] then self.house.items[id] = ns.Encode(r) end
  self.cache[id], self.dirty[id] = nil, nil
end

-- Write changed records back into SavedVariables (call before logout).
function Store:Flush()
  for id in pairs(self.dirty) do
    local r = self.cache[id]
    if r then self.house.items[id] = ns.Encode(r) end
  end
  self.dirty = {}
end

-- One observation of an item: lowest unit price, and (full scans only) market and quantity.
-- Hour profile rule: a full scan's value wins for its clock hour (first scan of that hour); browsing
-- and the sniper only fill an hour that has no value yet. Taking the minimum of many browse samples
-- would make the hours you play look cheaper than the hours you don't.
function Store:Observe(id, ts, lowest, market, qty)
  if not lowest or lowest <= 0 then return end
  local r = self:Get(id, true)
  local hi = floor(ts / 3600)
  if market then
    -- a market price saved in this hour means an earlier scan already set the hour's price
    local m = r.m
    if #m < 2 or floor(m[#m - 1] / 3600) ~= hi then r.b[hi] = lowest end
  elseif not r.b[hi] then
    r.b[hi] = lowest
  end
  if market then
    local m = r.m
    if #m >= 2 and floor(m[#m - 1] / 3600) == hi then m[#m] = market; m[#m - 1] = ts
    else m[#m + 1] = ts; m[#m + 1] = market end
    while #m > 60 do table.remove(m, 1); table.remove(m, 1) end
  end
  if self.house.mixed and market then self.house.mixed[id] = nil end
  if ts >= r.lt then
    r.lt, r.lm = ts, lowest
    if market then r.lk = market end
    if qty then r.lq = qty end
  end
  self.house.hours[hi] = true
  if not self.house.first or ts < self.house.first then self.house.first = ts end
  if not self.house.last or ts > self.house.last then self.house.last = ts end
  self:Touch(id)
end

-- After a full scan: units that disappeared since the previous full scan (sales, but also cancels
-- and expiries). items = { [id] = qty } for everything the scan saw. gone = { [id] = units that
-- vanished } from comparing the two scans' listings price by price, when both are in memory (new
-- postings then can't hide sales); otherwise the net change in quantity is used. skip = { [itemID]
-- = true } for items whose rows weren't complete: they're left out of the comparison.
local function BaseID(id) return tonumber(tostring(id):match("^(%d+)")) end

function Store:ScanBegin(ts)
  local fs = self.house.fullScans
  local prev = fs[#fs]
  local gap = prev and ts - prev or 0
  return { ts = ts, prev = prev, gap = gap, counting = prev and gap > 0 and gap <= ns.MAX_GAP or false }
end

local function CountSold(r, scan, left)
  -- decay by calendar time since the last update, so old market conditions fade in about a week
  local since = scan.ts - ((r.ta and r.ta > 0) and r.ta or scan.prev)
  local k = 0.5 ^ (max(0, since) / ns.HALF_LIFE)
  r.d = r.d * k + left
  r.c = r.c * k + scan.gap
  r.ta = scan.ts
end

-- An item the scan saw. left = units that vanished since the last scan, if known exactly.
function Store:ScanItem(scan, id, qty, left)
  local r = self:Get(id, true)
  if scan.counting and r.lf == scan.prev and not (self.house.mixed and self.house.mixed[id]) then
    CountSold(r, scan, left or max(0, r.fq - qty))
  end
  r.lf, r.fq = scan.ts, qty
  self:Touch(id)
end

-- An item the scan did NOT see: if the last scan did, all of it is gone.
function Store:ScanMissing(scan, id)
  if not scan.counting or (self.house.mixed and self.house.mixed[id]) then return end
  local r = self:Head(id)
  if not r or r.lf ~= scan.prev then return end
  CountSold(r, scan, r.fq)
  r.lf, r.fq = scan.ts, 0
  if self.cache[id] then self:Touch(id) return end
  local s = self.house.items[id]
  self.house.items[id] = EncodeHead(r) .. s:sub(s:find("|", 1, true), -1)
  self.stats[id] = nil
end

function Store:ScanEnd(scan)
  local fs = self.house.fullScans
  fs[#fs + 1] = scan.ts
  while #fs > 200 do table.remove(fs, 1) end
end

function Store:FullScanDone(ts, items, gone, skip)
  local scan = self:ScanBegin(ts)
  for _, id in ipairs(self:Keys()) do
    if not items[id] and not (skip and skip[BaseID(id)]) then self:ScanMissing(scan, id) end
  end
  for id, q in pairs(items) do
    if not (skip and skip[BaseID(id)]) then self:ScanItem(scan, id, q, gone and gone[id]) end
  end
  self:ScanEnd(scan)
end
ns.BaseID = BaseID

-- Units that vanished between two scans' listings, compared price by price (new postings at other prices
-- can't hide sales this way).
function ns.Vanished(old, new)
  local had, has, gone = {}, {}, 0
  for _, u in ipairs(old) do had[u[1]] = (had[u[1]] or 0) + u[2] end
  for _, u in ipairs(new or {}) do has[u[1]] = (has[u[1]] or 0) + u[2] end
  for p, q in pairs(had) do gone = gone + max(0, q - (has[p] or 0)) end
  return gone
end

-- Move a record to another key (a suffix became known), merging with what is already there.
function Store:Rekey(old, new)
  if old == new then return end
  local house = self.house
  local a = self:Peek(old)
  if a then
    local b = self:Get(new)
    if not b then
      self.cache[new] = a
    else
      for hi, v in pairs(a.b) do if not b.b[hi] then b.b[hi] = v end end
      local at, order = {}, {}
      for _, r in ipairs({ a, b }) do
        for i = 1, #r.m, 2 do
          if not at[r.m[i]] then order[#order + 1] = r.m[i] end
          at[r.m[i]] = r.m[i + 1]
        end
      end
      sort(order)
      b.m = {}
      for i = max(1, #order - 29), #order do b.m[#b.m + 1] = order[i]; b.m[#b.m + 1] = at[order[i]] end
      if a.lt > b.lt then b.lt, b.lq, b.lm, b.lk = a.lt, a.lq, a.lm, a.lk end
      if a.c > b.c then b.d, b.c, b.ta = a.d, a.c, a.ta end
      if a.lf > b.lf then b.lf, b.fq = a.lf, a.fq end
    end
    self:Touch(new)
    self:Save(new)
  end
  if house.names[old] then house.names[new] = house.names[new] or house.names[old] end
  house.items[old], house.names[old] = nil, nil
  self.cache[old], self.dirty[old], self.stats[old] = nil, nil, nil
end

-- Drop old data. Whole records are dropped by reading only their first field (no decoding);
-- old hourly entries inside a record are trimmed when that record is next decoded.
function Store:Prune(now, pause)
  local house, since = self.house, now - ns.WINDOW
  local oldHour = floor(since / 3600)
  self.pruneBefore = since
  local ids = {}
  for id in pairs(house.items) do ids[#ids + 1] = id end
  for i = 1, #ids do
    local id = ids[i]
    if pause then pause() end
    local str, live = house.items[id], self.cache[id]
    local lt = live and live.lt or str and tonumber(str:match("^(%d+)"))
    if str and (not lt or now - lt > ns.KEEP) then
      house.items[id], self.cache[id], self.stats[id], self.dirty[id] = nil, nil, nil, nil
      if house.mixed then house.mixed[id] = nil end
    elseif str and not live then
      -- the oldest hourly entry is stored first; trim the record if it's out of the window
      local first = tonumber(str:match("|(%d+)="))
      local firstM = tonumber(str:match("|[^|]*|(%d+)="))
      if (first and first < oldHour) or (firstM and firstM < since) then
        local r = ns.Decode(str)
        if r then
          Trim(r, since)
          house.items[id] = ns.Encode(r)
        end
      end
    end
  end
  for id in pairs(house.names) do if not house.items[id] and not self.cache[id] then house.names[id] = nil end end
  for hi in pairs(house.hours) do if hi < oldHour then house.hours[hi] = nil end end
end

-- Keep what was worked out. They're only a convenience, so they don't pile up.
local function Keep(self, id, s)
  if self.nstats >= 4000 then self.stats, self.nstats = {}, 0 end
  self.stats[id], self.nstats = s, self.nstats + 1
end

-- Statistics for one item.
-- { base (usual lowest price), usual (usual market value), min, mkt, qty, lastTs, turn, nobs, days,
--   hours = {[0..23] = % of base} }  Hours are UTC hours of the day.
-- Are this item's statistics worked out already?
function Store:HasStats(id, now)
  local s = self.stats[id]
  if s and now - s.at < 3600 then return true end
  return self.house.mixed and self.house.mixed[id] or not self.house.items[id] and not self.cache[id]   -- there are none
end

function Store:Stats(id, now)
  local s = self.stats[id]
  if s and now - s.at < 3600 then return not s.none and s or nil end
  if self.house.mixed and self.house.mixed[id] then return nil end
  local r = self:Peek(id)
  if not r then
    if self.house.items[id] then Keep(self, id, { at = now, none = true }) end   -- unreadable: don't try again and again
    return nil
  end
  local oldHour = floor((now - ns.WINDOW) / 3600)
  local recentHour = floor((now - 3 * 86400) / 3600)
  local vals, n, recent, nr, dayVals, nd, recentDays = {}, 0, {}, 0, {}, 0, {}
  for hi, v in pairs(r.b) do
    if hi >= oldHour then
      n = n + 1; vals[n] = v
      local day = floor(hi / 24)
      if hi >= recentHour then nr = nr + 1; recent[nr] = v; recentDays[day] = true end
      local dv = dayVals[day]
      if not dv then dv = {}; dayVals[day] = dv; nd = nd + 1 end
      dv[#dv + 1] = v
    end
  end
  if n == 0 then Keep(self, id, { at = now, none = true }) return nil end   -- nothing in the last 14 days
  -- price level: recent 3 days if there is enough, else the 14-day median
  local base14 = ns.Median(vals, n)
  local base = nr >= 3 and ns.Median(recent, nr) or base14
  -- for buying and reselling, trust the LOWER of recent and 14-day prices (falling markets)
  local low = math.min(base, base14)
  local trend = 0
  local nRecentDays = 0
  for _ in pairs(recentDays) do nRecentDays = nRecentDays + 1 end
  if nr >= 6 and nRecentDays >= 2 and base14 > 0 then
    local r3 = base / base14
    if r3 >= 1.08 then trend = 1 elseif r3 <= 0.92 then trend = -1 end
  end
  local mk, nm = {}, 0
  for i = 1, #r.m, 2 do
    if r.m[i] >= now - ns.WINDOW then nm = nm + 1; mk[nm] = r.m[i + 1] end
  end
  local usual = nm >= 3 and ns.Median(mk, nm) or base

  -- Hour of day, detrended: each hour's price relative to the median of its own day and the days
  -- either side (so a price that rises all week doesn't make late hours look dear), then shrunk
  -- toward 100% until many days are seen (so 3 noisy days can't fake a big gap).
  local refs = {}
  for day in pairs(dayVals) do
    local pool, np = {}, 0
    for d = day - 1, day + 1 do
      local dv = dayVals[d]
      if dv then for i = 1, #dv do np = np + 1; pool[np] = dv[i] end end
    end
    refs[day] = floor(MedianF(pool) + 0.5)
  end
  local byHour, offsetNow = {}, ns.TzOffset(now)
  for hi, v in pairs(r.b) do
    if hi >= oldHour then
      local ref = refs[floor(hi / 24)]
      if ref and ref > 0 then
        local h = HourOfDay(hi, offsetNow)
        local t = byHour[h]
        if not t then t = {}; byHour[h] = t end
        t[#t + 1] = v / ref
      end
    end
  end
  -- noise: how much single sightings scatter around their day's price (robust MAD); an hour pattern
  -- has to stand out from this before we call it real
  -- (scatter of each sighting around its own hour's typical value, so a real hour effect isn't noise)
  local dev, all = {}, {}
  for _, t in pairs(byHour) do
    if #t >= 2 then
      local med = MedianF(t)
      for i = 1, #t do dev[#dev + 1] = math.abs(t[i] - med); all[#all + 1] = t[i] end
    end
  end
  local mad = MedianF(dev) * 1.4826 * 100
  local hours, hoursN, nsum, nh = {}, {}, 0, 0
  for h, t in pairs(byHour) do
    local k = #t
    if k >= ns.MIN_DAYS_PER_HOUR then
      local raw = 100 * MedianF(t)
      hours[h] = round(100 + (raw - 100) * k / (k + ns.SHRINK))
      hoursN[h] = k
      nsum, nh = nsum + k, nh + 1
    end
  end
  local noise = nh > 0 and #all > 1 and mad / math.sqrt(nsum / nh) or 0
  local conf = min(1, n / 20, nd / 7)
  -- sales speed: nil = not measured yet; 0 = watched for 3+ hours and nothing sold
  local turn
  if r.c >= 3300 then
    local rate = r.d * 86400 / r.c
    if rate >= 0.05 then turn = round(rate * 10) / 10
    elseif r.c >= 3 * 3600 then turn = 0 end
  end
  s = {
    at = now, base = base, low = low, trend = trend, usual = usual, nmarket = nm, min = r.lm, mkt = r.lk > 0 and r.lk or r.lm, qty = r.lq,
    lastTs = r.lt, turn = turn, nobs = n, days = nd, hours = hours, hoursN = hoursN, conf = conf, noise = noise,
  }
  Keep(self, id, s)
  return s
end

-- The last 14 days on your clock: [0] = today, [1] = yesterday... of { low, mid, high } lowest prices.
function Store:Days(id, now)
  if self.house.mixed and self.house.mixed[id] then return {} end
  local r = self:Peek(id)
  if not r then return {} end
  local today, lists, out = floor((now + ns.TzOffset(now)) / 86400), {}, {}
  for hi, v in pairs(r.b) do
    local ts = hi * 3600
    local d = today - floor((ts + ns.TzOffset(ts)) / 86400)
    if d >= 0 and d <= 13 then
      lists[d] = lists[d] or {}
      table.insert(lists[d], v)
    end
  end
  for d, t in pairs(lists) do
    local mid = floor(MedianF(t) + 0.5)
    out[d] = { low = t[1], mid = mid, high = t[#t] }   -- MedianF sorted it
  end
  return out
end

function Store:AllStats(now)
  local out = {}
  for _, id in ipairs(self:Keys()) do
    local s = self:Stats(id, now)
    if s then out[id] = s end
  end
  return out
end

-- History summary for the "not enough history" notes.
function Store:Summary(now)
  local hours, days, hourOfDay, offsetNow = 0, {}, {}, ns.TzOffset(now)
  local oldHour = floor((now - ns.WINDOW) / 3600)
  for hi in pairs(self.house.hours) do
    if hi >= oldHour then
      hours = hours + 1
      days[floor(hi / 24)] = true
      local h = HourOfDay(hi, offsetNow)
      hourOfDay[h] = (hourOfDay[h] or 0) + 1
    end
  end
  local nd, ready = 0, 0
  for _ in pairs(days) do nd = nd + 1 end
  for _, c in pairs(hourOfDay) do if c >= ns.MIN_DAYS_PER_HOUR then ready = ready + 1 end end
  local full, watched = 0, 0
  local fs = self.house.fullScans
  for i, t in ipairs(fs) do
    if t >= now - ns.WINDOW then full = full + 1 end
    if i > 1 and t - fs[i - 1] <= ns.MAX_GAP then watched = watched + (t - fs[i - 1]) end
  end
  local minutes = floor(watched / 60)
  return { hours = hours, days = nd, readyHours = ready, fullScans = full, watchedMin = minutes,
           turnReady = minutes >= 60, hourCounts = hourOfDay,
           first = self.house.first, last = self.house.last }
end

return ns
