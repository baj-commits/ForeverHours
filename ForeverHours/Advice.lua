-- ForeverHours: turns price history into deals / buy / sell / farm / flip lists. Pure Lua (testable outside WoW).
local _, ns = ...
ns = ns or {}

local floor, max, min = math.floor, math.max, math.min
local dateFn = date or os.date

ns.MIN_HOURS_FOR_PATTERN = 4   -- hours of the day with data before we name an item's best hours
ns.NOW_MAX_AGE = 60 * 60       -- a price older than this is not "now"

function ns.CurrentUTCHour(now) return floor(now / 3600) % 24 end

-- Local clock time ("14:00", or "14:30" in half-hour time zones) when UTC hour h next starts.
function ns.HourLabel(h, now)
  local hourStart = now - now % 3600
  local ts = hourStart + ((h - ns.CurrentUTCHour(now)) % 24) * 3600
  return dateFn("%H:%M", ts), ts
end

-- Cheapest and dearest hour of the day for one item (nil until MIN_HOURS_FOR_PATTERN hours are known).
function ns.Pattern(s)
  local n, lowH, lowP, highH, highP = 0
  for h = 0, 23 do
    local p = s.hours[h]
    if p then
      n = n + 1
      if not lowP or p < lowP then lowH, lowP = h, p end
      if not highP or p > highP then highH, highP = h, p end
    end
  end
  if n < ns.MIN_HOURS_FOR_PATTERN then return nil, n end
  return {
    n = n, lowH = lowH, lowPct = lowP, highH = highH, highPct = highP,
    lowPrice = floor(s.base * lowP / 100 + 0.5), highPrice = floor(s.base * highP / 100 + 0.5),
    gapPct = lowP > 0 and floor((highP - lowP) * 100 / lowP + 0.5) or 0,
  }, n
end

-- Lowest price right now: from AH browsing/scans in the last hour.
local function NowPrice(id, s, ctx)
  local live = ctx.live and ctx.live[id]
  if live and ctx.now - live.ts <= ns.NOW_MAX_AGE then return live.price, live.ts end
  if s.lastTs and ctx.now - s.lastTs <= ns.NOW_MAX_AGE then return s.min, s.lastTs end
end
ns.NowPrice = NowPrice

local function Row(id, s)
  local r = { id = id, usual = s.usual, base = s.base, turn = s.turn, nobs = s.nobs, qty = s.qty }
  local pat = ns.Pattern(s)
  if pat then for k, v in pairs(pat) do r[k] = v end end
  return r
end

local function Eligible(s, ctx)
  return s.usual >= ctx.minPrice and s.nobs >= ns.MIN_OBS_FOR_USUAL
     and (not ctx.hasTurnover or s.turn == 0 or s.turn >= ctx.minTurn)
end

-- Sales speed weight: favour items that actually move.
local function Speed(s) return max(1, min(s.turn > 0 and s.turn or 1, 50)) end

-- BUY: cheap right now, or usually cheap within the next `lookahead` hours.
function ns.BuildBuy(stats, ctx)
  local out, cur, limit = {}, ns.CurrentUTCHour(ctx.now), 100 - ctx.buyPct
  for id, s in pairs(stats) do
    if Eligible(s, ctx) then
      local bestK, bestP
      for k = 0, ctx.lookahead do
        local p = s.hours[(cur + k) % 24]
        if p and p <= limit and (not bestP or p < bestP) then bestK, bestP = k, p end
      end
      local nowP = NowPrice(id, s, ctx)
      local nowPct = nowP and s.base > 0 and floor(nowP * 100 / s.base + 0.5) or nil
      local cheapNow = nowPct and nowPct <= limit
      if bestP or cheapNow then
        local r = Row(id, s)
        r.when, r.whenH, r.whenPct = bestK, bestK and (cur + bestK) % 24, bestP
        r.nowPrice, r.nowPct, r.cheapNow = nowP, nowPct, cheapNow
        local pct = min(bestP or 1000, cheapNow and nowPct or 1000)
        r.saving = floor(s.base * (100 - pct) / 100)
        r.score = r.saving * Speed(s)
        out[#out + 1] = r
      end
    end
  end
  table.sort(out, function(a, b) return a.score > b.score end)
  return out
end

-- FARM: usual price x units leaving the AH per day.
function ns.BuildFarm(stats, ctx)
  local out = {}
  for id, s in pairs(stats) do
    if s.usual >= ctx.minPrice and s.nobs >= ns.MIN_OBS_FOR_USUAL and s.turn >= max(0.5, ctx.minTurn) then
      local r = Row(id, s)
      r.perDay = floor(s.usual * s.turn)
      r.score = r.perDay
      out[#out + 1] = r
    end
  end
  table.sort(out, function(a, b) return a.score > b.score end)
  return out
end

-- FLIP: buy at the cheap hour, sell at the dear hour, profit after the AH cut.
function ns.BuildFlip(stats, ctx)
  local out = {}
  for id, s in pairs(stats) do
    if Eligible(s, ctx) then
      local r = Row(id, s)
      if r.lowH then
        r.net = floor(r.highPrice * (100 - ctx.cutPct) / 100) - r.lowPrice
        if r.net > 0 and r.gapPct >= ctx.flipPct then
          r.netPct = floor(r.net * 100 / max(1, r.lowPrice) + 0.5)
          r.score = r.net * Speed(s)
          out[#out + 1] = r
        end
      end
    end
  end
  table.sort(out, function(a, b) return a.score > b.score end)
  return out
end

-- DEAL for one item: listings ({unitPrice, qty or nil}) you could buy and resell at the usual market
-- value after the cut with dealPct profit, or sell to a vendor for more than you paid.
function ns.DealFor(id, units, s, ctx, vendorPrice, src, ts)
  if not s and not (vendorPrice and vendorPrice > 0) then return nil end
  local trusted = s and s.nobs >= ns.MIN_OBS_FOR_USUAL and s.usual >= ctx.minPrice
  local resale = trusted and floor(s.usual * (100 - ctx.cutPct) / 100) or 0
  local maxAH = trusted and floor(resale * 100 / (100 + ctx.dealPct)) or 0
  local vend = vendorPrice or 0
  local qty, cost, value, cheapest, exact, vendorOnly = 0, 0, 0, nil, true, true
  for _, u in ipairs(units) do
    local p, q = u[1], u[2] or 1
    local viaAH = p <= maxAH
    local viaVendor = vend > p
    if viaAH or viaVendor then
      if u[2] == nil then exact = false end
      local sell = max(viaAH and resale or 0, vend)
      if sell == resale and viaAH then vendorOnly = false end
      qty, cost, value = qty + q, cost + p * q, value + sell * q
      if not cheapest or p < cheapest then cheapest = p end
    end
  end
  if qty == 0 then return nil end
  local d = {
    id = id, src = src, ts = ts, price = cheapest, qty = qty, exact = exact, cost = cost,
    profit = value - cost, vendor = vendorOnly, vendorPrice = vend, resale = resale,
    usual = s and s.usual or 0, turn = s and s.turn or 0,
    discount = s and s.usual > 0 and floor(100 - cheapest * 100 / s.usual + 0.5) or nil,
  }
  if s then
    local pat = ns.Pattern(s)
    if pat then for k, v in pairs(pat) do d[k] = v end end
    if s.turn > 0 and not vendorOnly then d.daysToSell = qty / s.turn end
  end
  return d
end

-- SELL: what's in your bags, what it's worth, and when to post it.
-- bag = { {id=, count=, vendor=}, ... }
function ns.BuildSell(bag, stats, ctx)
  local out, total = {}, 0
  local cur = ns.CurrentUTCHour(ctx.now)
  for _, b in ipairs(bag) do
    local s = stats[b.id]
    local vendor = (b.vendor or 0) * b.count
    if s and s.nobs >= ns.MIN_OBS_FOR_USUAL then
      local r = Row(b.id, s)
      r.count, r.vendorEach = b.count, b.vendor or 0
      r.ahEach = floor(s.usual * (100 - ctx.cutPct) / 100)
      r.value = max(r.ahEach, r.vendorEach) * b.count
      if r.vendorEach >= r.ahEach then
        r.advice, r.adviceH = "vendor", nil
      elseif r.highH then
        local nowP = s.hours[cur]
        if nowP and nowP >= r.highPct - 3 then r.advice = "now"
        else r.advice, r.adviceH = "wait", r.highH end
      else
        r.advice = "post"
      end
      r.nowPrice = NowPrice(b.id, s, ctx)
      total = total + r.value
      r.score = r.value
      out[#out + 1] = r
    elseif vendor > 0 then
      total = total + vendor
    end
  end
  table.sort(out, function(a, b) return a.score > b.score end)
  return out, total
end

-- Plain-language notes about how much history there is.
function ns.HistoryNotes(sum, ctx)
  local notes = {}
  if not sum or sum.hours == 0 then
    notes[1] = "No price history yet. Open the auction house and press Scan (one full scan per 15 min), "
      .. "or just browse - everything you see is recorded."
    return notes, "none"
  end
  local level = "full"
  if sum.hours < ns.MIN_OBS_FOR_USUAL then
    level = "thin"
    notes[#notes + 1] = ("Not enough history yet: prices from %d clock hour(s). Usual prices need %d different hours; "
      .. "best buy/sell hours need each hour seen on %d different days."):format(sum.hours, ns.MIN_OBS_FOR_USUAL, ns.MIN_DAYS_PER_HOUR)
  elseif sum.readyHours < ns.MIN_HOURS_FOR_PATTERN then
    level = "nohours"
    notes[#notes + 1] = ("Usual prices are ready. Best buy/sell hours need %d hours of the day each seen on %d different days "
      .. "(you have %d of %d) - scan at different times of day over a few days."):format(ns.MIN_HOURS_FOR_PATTERN,
      ns.MIN_DAYS_PER_HOUR, sum.readyHours, ns.MIN_HOURS_FOR_PATTERN)
  elseif sum.readyHours < 24 then
    level = "partial"
    notes[#notes + 1] = ("Hour patterns cover %d of 24 hours; best/worst hours come only from those. Scan at other times to fill the gaps.")
      :format(sum.readyHours)
  end
  if sum.fullScans < 2 then
    notes[#notes + 1] = "Sales speed (Farm list) needs full scans less than 2 hours apart."
  end
  return notes, level
end

return ns
