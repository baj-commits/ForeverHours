-- ForeverHours: price history kept in SavedVariables, built only from your own AH scans and browsing.
-- Pure Lua (no WoW API calls) so it can be tested outside the game.
--
-- Per auction house, per item, one record:
-- Items are keyed by itemID, or "itemID:suffixID" for random-suffix gear ("of the Eagle"), which is
-- priced separately.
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

local function MedianF(t)
  local n = #t
  if n == 0 then return 1 end
  local c = {}
  for i = 1, n do c[i] = t[i] end
  sort(c)
  local mid = floor(n / 2)
  if n % 2 == 1 then return c[mid + 1] end
  return (c[mid] + c[mid + 1]) / 2
end
ns.MedianF = MedianF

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
  return ("%d,%d,%d,%d,%.1f,%d,%d,%d,%d|%s|%s"):format(r.lt, r.lq, r.lm, r.lk, r.d, floor(r.c), r.lf, r.fq,
    r.ta or 0, table.concat(b, ","), table.concat(m, ","))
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

local function NewRecord()
  return { lt = 0, lq = 0, lm = 0, lk = 0, d = 0, c = 0, lf = 0, fq = 0, ta = 0, b = {}, m = {} }
end

-------------------------------------------------------------------- the store for one auction house
-- house = ForeverHoursDB.houses[key] = { items = {[id] = encoded}, fullScans = {ts...}, browseHours = {[hourIndex]=true} }
local Store = {}
Store.__index = Store

function ns.OpenStore(house)
  house.items = house.items or {}
  house.fullScans = house.fullScans or {}
  house.hours = house.hours or {}
  house.names = house.names or {}
  return setmetatable({ house = house, cache = {}, dirty = {}, stats = {} }, Store)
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

-- Every item key: saved records plus ones learned this session that aren't saved yet.
function Store:Keys()
  local keys, seen = {}, {}
  for id in pairs(self.house.items) do keys[#keys + 1] = id; seen[id] = true end
  for id in pairs(self.cache) do if not seen[id] then keys[#keys + 1] = id end end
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
    r.sh = r.sh or {}
    if not r.sh[hi] then r.b[hi] = lowest; r.sh[hi] = true end
  elseif not r.b[hi] then
    r.b[hi] = lowest
  end
  if market then
    local m = r.m
    if #m >= 2 and floor(m[#m - 1] / 3600) == hi then m[#m] = market; m[#m - 1] = ts
    else m[#m + 1] = ts; m[#m + 1] = market end
    while #m > 60 do table.remove(m, 1); table.remove(m, 1) end
  end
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

function Store:FullScanDone(ts, items, gone, skip)
  local fs = self.house.fullScans
  local prev = fs[#fs]
  local gap = prev and ts - prev or 0
  local counting = prev and gap > 0 and gap <= ns.MAX_GAP
  if counting then
    for _, id in ipairs(self:Keys()) do
      local r = self:Get(id)
      if r and r.lf == prev and not (skip and skip[BaseID(id)]) then
        local now = items[id] or 0
        local left = (gone and gone[id]) or max(0, r.fq - now)
        -- decay by calendar time since the last update, so old market conditions fade in about a week
        local since = ts - ((r.ta and r.ta > 0) and r.ta or prev)
        local k = 0.5 ^ (max(0, since) / ns.HALF_LIFE)
        r.d = r.d * k + left
        r.c = r.c * k + gap
        r.ta = ts
        if not items[id] then r.lf, r.fq = ts, 0 end
        self:Touch(id)
      end
    end
  end
  for id, q in pairs(items) do
    if not (skip and skip[BaseID(id)]) then
      local r = self:Get(id, true)
      r.lf, r.fq = ts, q
      self:Touch(id)
    end
  end
  fs[#fs + 1] = ts
  while #fs > 200 do table.remove(fs, 1) end
end

-- Drop old data. Whole records are dropped by reading only their first field (no decoding);
-- old hourly entries inside a record are trimmed when that record is next decoded.
function Store:Prune(now)
  local oldHour = floor((now - ns.WINDOW) / 3600)
  for id, str in pairs(self.house.items) do
    local live = self.cache[id]
    local lt = live and live.lt or tonumber(str:match("^(%d+)"))
    if not lt or now - lt > ns.KEEP then
      self.house.items[id], self.cache[id], self.stats[id], self.dirty[id] = nil, nil, nil, nil
      self.house.names[id] = nil
    elseif not live then
      -- the oldest hourly entry is stored first; trim the record if it's out of the window
      local first = tonumber(str:match("|(%d+)="))
      local firstM = tonumber(str:match("|[^|]*|(%d+)="))
      if (first and first < oldHour) or (firstM and firstM < now - ns.WINDOW) then
        local r = ns.Decode(str)
        if r then
          Trim(r, now - ns.WINDOW)
          self.house.items[id] = ns.Encode(r)
        end
      end
    end
  end
  for hi in pairs(self.house.hours) do if hi < oldHour then self.house.hours[hi] = nil end end
  self.pruneBefore = now - ns.WINDOW
end

-- Statistics for one item.
-- { base (usual lowest price), usual (usual market value), min, mkt, qty, lastTs, turn, nobs, days,
--   hours = {[0..23] = % of base} }  Hours are UTC hours of the day.
function Store:Stats(id, now)
  local s = self.stats[id]
  if s and now - s.at < 3600 then return s end
  local r = self:Get(id)
  if not r then return nil end
  local oldHour = floor((now - ns.WINDOW) / 3600)
  local recentHour = floor((now - 3 * 86400) / 3600)
  local vals, n, recent, nr, dayVals, nd = {}, 0, {}, 0, {}, 0
  for hi, v in pairs(r.b) do
    if hi >= oldHour then
      n = n + 1; vals[n] = v
      if hi >= recentHour then nr = nr + 1; recent[nr] = v end
      local day = floor(hi / 24)
      local dv = dayVals[day]
      if not dv then dv = {}; dayVals[day] = dv; nd = nd + 1 end
      dv[#dv + 1] = v
    end
  end
  if n == 0 then return nil end
  -- price level: recent 3 days if there is enough, else the 14-day median
  local base14 = ns.Median(vals, n)
  local base = nr >= 3 and ns.Median(recent, nr) or base14
  -- for buying and reselling, trust the LOWER of recent and 14-day prices (falling markets)
  local low = math.min(base, base14)
  local trend = 0
  local recentDays = {}
  for hi in pairs(r.b) do if hi >= recentHour then recentDays[floor(hi / 24)] = true end end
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
    local pool = {}
    for d = day - 1, day + 1 do
      local dv = dayVals[d]
      if dv then for i = 1, #dv do pool[#pool + 1] = dv[i] end end
    end
    refs[day] = ns.Median(pool)
  end
  local byHour = {}
  for hi, v in pairs(r.b) do
    if hi >= oldHour then
      local ref = refs[floor(hi / 24)]
      if ref and ref > 0 then
        local h = hi % 24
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
  self.stats[id] = s
  return s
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
  local hours, days, hourOfDay = 0, {}, {}
  local oldHour = floor((now - ns.WINDOW) / 3600)
  for hi in pairs(self.house.hours) do
    if hi >= oldHour then
      hours = hours + 1
      days[floor(hi / 24)] = true
      local h = hi % 24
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
