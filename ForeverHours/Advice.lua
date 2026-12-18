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
  if n < ns.MIN_HOURS_FOR_PATTERN or (s.conf or 1) < 0.3 then return nil, n end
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

ns.UNDERCUT = 0.03   -- assume you sell ~3% under the usual price

-- Chance a listing of yours sells within a day: daily sales vs. units listed. Rough; 0.5 when unknown.
function ns.PSell(s)
  if not s or s.turn <= 0 then return 0.5 end
  local p = s.turn / (s.turn + max(1, s.qty) * 0.25)
  return max(0.2, min(0.95, p))
end

-- Net copper per unit if you post at `price` (default: usual - undercut): after the AH cut and the
-- deposit you expect to lose on listings that don't sell.
function ns.NetSale(key, s, ctx, price)
  price = price or floor(s.usual * (1 - ns.UNDERCUT))
  local dep = ctx.deposit and ctx.deposit(key) or 0
  return floor(price * (100 - ctx.cutPct) / 100 - dep * (1 - ns.PSell(s)))
end

-- How many units the market takes in about two days.
function ns.Absorb(s)
  if s and s.turn > 0 then return max(1, floor(s.turn * 2)) end
  return 5
end

function ns.ConfLabel(c)
  if not c then return "" end
  if c >= 0.7 then return "|cff5fd38dhigh confidence|r" end
  if c >= 0.4 then return "|cffffc857medium confidence|r" end
  return "|cffff7a6blow confidence|r"
end

local function Row(id, s)
  local r = { id = id, usual = s.usual, base = s.base, turn = s.turn, nobs = s.nobs, qty = s.qty, conf = s.conf }
  local pat = ns.Pattern(s)
  if pat then for k, v in pairs(pat) do r[k] = v end end
  return r
end

local function Eligible(s, ctx)
  return s.usual >= ctx.minPrice and s.nobs >= ns.MIN_OBS_FOR_USUAL
     and (not ctx.hasTurnover or s.turn == 0 or s.turn >= ctx.minTurn)
end

-- Sales speed weight: favour items that actually move.
local function Speed(s) return max(1, min(s.turn > 0 and s.turn or 1, 50)) * (s.conf or 1) end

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
      r.perDay = floor(ns.NetSale(id, s, ctx) * min(s.turn, 200))
      r.score = r.perDay * (s.conf or 1)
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
        r.net = ns.NetSale(id, s, ctx, floor(r.highPrice * (1 - ns.UNDERCUT))) - r.lowPrice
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

-- DEAL for one item: listings ({unitPrice, qty or nil}, cheapest first) you could buy and resell at the
-- usual price (minus undercut, AH cut and expected deposit loss) with dealPct profit, capped at what the
-- market absorbs in ~2 days; or sell to a vendor for more than you paid.
function ns.DealFor(id, units, s, ctx, vendorPrice, src, ts)
  if not s and not (vendorPrice and vendorPrice > 0) then return nil end
  local trusted = s and s.nobs >= ns.MIN_OBS_FOR_USUAL and s.usual >= ctx.minPrice and (s.conf or 1) >= 0.2
  local net = trusted and ns.NetSale(id, s, ctx) or 0
  local maxAH = trusted and floor(net * 100 / (100 + ctx.dealPct)) or 0
  local vend = vendorPrice or 0
  local cap = trusted and ns.Absorb(s) or 0
  local qty, cost, value, cheapest, exact, ahQty, vendQty = 0, 0, 0, nil, true, 0, 0
  table.sort(units, function(a, b) return a[1] < b[1] end)
  for _, u in ipairs(units) do
    local p, q = u[1], u[2] or 1
    if u[2] == nil then exact = false end
    local take = 0
    if p <= maxAH and ahQty < cap and net >= vend then
      take = min(q, cap - ahQty); ahQty = ahQty + take
      value = value + net * take
    elseif vend > p then
      take = min(q, 200 - vendQty); vendQty = vendQty + take
      value = value + vend * take
    end
    if take > 0 then
      qty, cost = qty + take, cost + p * take
      if not cheapest or p < cheapest then cheapest = p end
    end
  end
  if qty == 0 or value <= cost then return nil end
  local d = {
    id = id, src = src, ts = ts, price = cheapest, qty = qty, exact = exact, cost = cost,
    profit = value - cost, vendor = ahQty == 0, vendorPrice = vend, resale = net,
    usual = s and s.usual or 0, turn = s and s.turn or 0, conf = s and s.conf,
    discount = s and s.usual > 0 and floor(100 - cheapest * 100 / s.usual + 0.5) or nil,
  }
  if s then
    local pat = ns.Pattern(s)
    if pat then for k, v in pairs(pat) do d[k] = v end end
    if s.turn > 0 and ahQty > 0 then d.daysToSell = ahQty / s.turn end
  end
  return d
end

-- Suggested posting price from the listings you last saw: undercut the cheapest by 1c, unless it's a
-- lone cheap listing well under usual - then don't race it down, post just under the next price.
function ns.PostPrice(s, ladder, liveMin)
  local prices = {}
  if ladder then for _, u in ipairs(ladder) do prices[#prices + 1] = u[1] end end
  if liveMin then prices[#prices + 1] = liveMin end
  table.sort(prices)
  local lowest = prices[1]
  if not lowest then return floor(s.usual * (1 - ns.UNDERCUT)), "no current listings seen - usual price" end
  if lowest >= s.usual * 0.85 then return max(1, lowest - 1), "1c under the cheapest listing" end
  for i = 2, #prices do
    if prices[i] >= s.usual * 0.85 then
      return max(1, prices[i] - 1), "skip the cheap listing(s), 1c under the next price"
    end
  end
  return floor(s.usual * (1 - ns.UNDERCUT)), "everything listed is far under usual - post at usual or wait"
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
      local ladder = ctx.ladder and ctx.ladder[b.id]
      local live = ctx.live and ctx.live[b.id]
      r.post, r.postWhy = ns.PostPrice(s, ladder, live and ctx.now - live.ts <= 3600 and live.price or nil)
      r.ahEach = ns.NetSale(b.id, s, ctx, r.post)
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
      r.vendorPrice = r.vendorEach
      out[#out + 1] = r
    elseif vendor > 0 then
      total = total + vendor
    end
  end
  table.sort(out, function(a, b) return a.score > b.score end)
  return out, total
end

-- Next local hours worth scanning: hours of the day not yet "ready", soonest first.
function ns.HoursToFill(hourCounts, now, maxN)
  local out, cur = {}, ns.CurrentUTCHour(now)
  for k = 1, 23 do
    local h = (cur + k) % 24
    if (hourCounts[h] or 0) < ns.MIN_DAYS_PER_HOUR then out[#out + 1] = ns.HourLabel(h, now) end
    if #out >= (maxN or 4) then break end
  end
  return out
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
