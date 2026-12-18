-- ForeverHours: price history kept in SavedVariables, built only from your own AH scans and browsing.
-- Pure Lua (no WoW API calls) so it can be tested outside the game.
--
-- Per auction house, per item, one record:
--   b  = { [hourIndex] = lowest unit price seen in that clock hour }   hourIndex = floor(unixTime / 3600)
--        (full scans and browsing both feed this; kept 14 days)
--   m  = { ts1, market1, ts2, market2, ... }  market price from full scans (avg of cheapest 25%), last 30, 14 days
--   lt, lq, lm, lk  = time, quantity, lowest and market of the latest observation
--   d, c = units that left the AH, seconds watched (between full scans <= 2 h apart, decays over ~a week)
--   lf, fq = time and quantity of the latest full scan that saw the item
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
  return ("%d,%d,%d,%d,%.1f,%d,%d,%d|%s|%s"):format(r.lt, r.lq, r.lm, r.lk, r.d, r.c, r.lf, r.fq,
    table.concat(b, ","), table.concat(m, ","))
end

function ns.Decode(s)
  local head, bs, ms = s:match("^([^|]*)|([^|]*)|(.*)$")
  if not head then return nil end
  local lt, lq, lm, lk, d, c, lf, fq = head:match("^(%d+),(%d+),(%d+),(%d+),([%d%.]+),(%d+),(%d+),(%d+)$")
  if not lt then return nil end
  local r = { lt = tonumber(lt), lq = tonumber(lq), lm = tonumber(lm), lk = tonumber(lk), d = tonumber(d),
              c = tonumber(c), lf = tonumber(lf), fq = tonumber(fq), b = {}, m = {} }
  local prev
  for plus, hi, v in bs:gmatch("(%+?)(%d+)=(%d+)") do
    hi = tonumber(hi)
    if plus == "+" and prev then hi = prev + hi end
    r.b[hi], prev = tonumber(v), hi
  end
  prev = nil
  for plus, ts, v in ms:gmatch("(%+?)(%d+)=(%d+)") do
    ts = tonumber(ts)
    if plus == "+" and prev then ts = prev + ts end
    r.m[#r.m + 1] = ts; r.m[#r.m + 1] = tonumber(v)
    prev = ts
  end
  return r
end

local function NewRecord()
  return { lt = 0, lq = 0, lm = 0, lk = 0, d = 0, c = 0, lf = 0, fq = 0, b = {}, m = {} }
end

-------------------------------------------------------------------- the store for one auction house
-- house = ForeverHoursDB.houses[key] = { items = {[id] = encoded}, fullScans = {ts...}, browseHours = {[hourIndex]=true} }
local Store = {}
Store.__index = Store

function ns.OpenStore(house)
  house.items = house.items or {}
  house.fullScans = house.fullScans or {}
  house.hours = house.hours or {}
  return setmetatable({ house = house, cache = {}, dirty = {}, stats = {} }, Store)
end

function Store:Get(id, create)
  local r = self.cache[id]
  if r then return r end
  local s = self.house.items[id]
  if s then r = ns.Decode(s) end
  if not r and create then r = NewRecord() end
  if r then self.cache[id] = r end
  return r
end

function Store:Touch(id)
  self.dirty[id] = true
  self.stats[id] = nil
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
function Store:Observe(id, ts, lowest, market, qty)
  if not lowest or lowest <= 0 then return end
  local r = self:Get(id, true)
  local hi = floor(ts / 3600)
  local old = r.b[hi]
  -- within the same clock hour keep the newest full-scan value, else the newest value
  if not old or market or not r.fullHour or r.fullHour ~= hi then r.b[hi] = lowest end
  if market then
    r.fullHour = hi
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

-- After a full scan: units that disappeared since the previous full scan (sales, cancels, expiries).
-- items = { [id] = qty } for everything the scan saw.
function Store:FullScanDone(ts, items)
  local fs = self.house.fullScans
  local prev = fs[#fs]
  local gap = prev and ts - prev or 0
  local counting = prev and gap > 0 and gap <= ns.MAX_GAP
  local k = counting and 0.5 ^ (gap / ns.HALF_LIFE) or 1
  if counting then
    for id in pairs(self.house.items) do
      local r = self:Get(id)
      if r and r.lf == prev then
        local now = items[id] or 0
        r.d = r.d * k + max(0, r.fq - now)
        r.c = r.c * k + gap
        if not items[id] then r.lf, r.fq = ts, 0 end
        self:Touch(id)
      end
    end
  end
  for id, q in pairs(items) do
    local r = self:Get(id, true)
    r.lf, r.fq = ts, q
    self:Touch(id)
  end
  fs[#fs + 1] = ts
  while #fs > 200 do table.remove(fs, 1) end
end

-- Drop old data (call once per session).
function Store:Prune(now)
  local oldHour = floor((now - ns.WINDOW) / 3600)
  for id in pairs(self.house.items) do
    local r = self:Get(id)
    if not r or now - r.lt > ns.KEEP then
      self.house.items[id], self.cache[id], self.stats[id], self.dirty[id] = nil, nil, nil, nil
    else
      local changed = false
      for hi in pairs(r.b) do if hi < oldHour then r.b[hi] = nil; changed = true end end
      while #r.m >= 2 and r.m[1] < now - ns.WINDOW do table.remove(r.m, 1); table.remove(r.m, 1); changed = true end
      if changed then self:Touch(id) end
    end
  end
  for hi in pairs(self.house.hours) do if hi < oldHour then self.house.hours[hi] = nil end end
end

-- Statistics for one item.
-- { base (usual lowest price), usual (usual market value), min, mkt, qty, lastTs, turn, nobs, days,
--   hours = {[0..23] = % of base} }  Hours are UTC hours of the day.
function Store:Stats(id, now)
  local s = self.stats[id]
  if s then return s end
  local r = self:Get(id)
  if not r then return nil end
  local oldHour = floor((now - ns.WINDOW) / 3600)
  local vals, n, byHour, dayset, nd = {}, 0, {}, {}, 0
  for hi, v in pairs(r.b) do
    if hi >= oldHour then
      n = n + 1; vals[n] = v
      local h = hi % 24
      local t = byHour[h]
      if not t then t = {}; byHour[h] = t end
      t[#t + 1] = v
      local day = floor(hi / 24)
      if not dayset[day] then dayset[day] = true; nd = nd + 1 end
    end
  end
  if n == 0 then return nil end
  local base = ns.Median(vals, n)
  local mk, nm = {}, 0
  for i = 1, #r.m, 2 do
    if r.m[i] >= now - ns.WINDOW then nm = nm + 1; mk[nm] = r.m[i + 1] end
  end
  local usual = nm >= 3 and ns.Median(mk, nm) or base
  local hours = {}
  if base > 0 then
    for h, t in pairs(byHour) do
      if #t >= ns.MIN_DAYS_PER_HOUR then hours[h] = round(100 * ns.Median(t) / base) end
    end
  end
  s = {
    base = base, usual = usual, nmarket = nm, min = r.lm, mkt = r.lk > 0 and r.lk or r.lm, qty = r.lq,
    lastTs = r.lt, turn = r.c >= 4 * 3600 and round(r.d * 86400 / r.c * 10) / 10 or 0,
    nobs = n, days = nd, hours = hours,
  }
  self.stats[id] = s
  return s
end

function Store:AllStats(now)
  local out = {}
  for id in pairs(self.house.items) do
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
  local full = 0
  for _, t in ipairs(self.house.fullScans) do if t >= now - ns.WINDOW then full = full + 1 end end
  return { hours = hours, days = nd, readyHours = ready, fullScans = full,
           first = self.house.first, last = self.house.last }
end

return ns
