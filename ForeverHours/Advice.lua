-- ForeverHours: turns price history into Deals / Shopping list / My Bags / Farming / Flip lists.
-- Pure Lua (testable outside WoW). Created by Baj.
local _, ns = ...
ns = ns or {}

local floor, max, min = math.floor, math.max, math.min
local dateFn = date or os.date

ns.MIN_HOURS_FOR_PATTERN = 4   -- hours of the day with data before we name an item's best hours
ns.NOW_MAX_AGE = 60 * 60       -- a price older than this is not "now"
ns.SATURATED_DAYS = 5          -- more than this many days to sell = "saturated"

function ns.CurrentUTCHour(now) return floor(now / 3600) % 24 end

-- Local clock time ("14:00", or "14:30" in half-hour time zones) when UTC hour h next starts.
function ns.HourLabel(h, now)
  local hourStart = now - now % 3600
  local ts = hourStart + ((h - ns.CurrentUTCHour(now)) % 24) * 3600
  return dateFn("%H:%M", ts), ts
end

-- Cheapest and priciest hour of the day for one item (nil until enough hours and sightings).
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
  -- the cheapest and priciest of many noisy hours always differ a bit; only call it a real swing
  -- when the gap is clearly bigger than normal scatter
  local flat = (highP - lowP) <= 2 * (s.noise or 0)
  return {
    n = n, lowH = lowH, lowPct = lowP, highH = highH, highPct = highP, flat = flat,
    lowPrice = floor(s.base * lowP / 100 + 0.5), highPrice = floor(s.base * highP / 100 + 0.5),
    gapPct = (lowP > 0 and not flat) and floor((highP - lowP) * 100 / lowP + 0.5) or 0,
  }, n
end

-- Lowest price right now: from AH browsing/scans in the last hour.
local function NowPrice(id, s, ctx)
  local live = ctx.live and ctx.live[id]
  if live and ctx.now - live.ts <= ns.NOW_MAX_AGE then return live.price, live.ts end
  -- a search or full scan since then didn't find it any more
  local searched = ctx.ladderAt and ctx.ladderAt[id]
  if s.lastTs and max(searched or 0, ctx.scannedAt or 0) > s.lastTs then return nil end
  if s.lastTs and ctx.now - s.lastTs <= ns.NOW_MAX_AGE then return s.min, s.lastTs end
end
ns.NowPrice = NowPrice

-- The price you can realistically sell at: the cheapest listing you'll compete with, using the
-- lower of the recent (3-day) and 14-day typical lowest prices, so falling markets don't fool us.
function ns.RefPrice(s) return s.low or s.base end

-- Sales speed: s.turn is nil until measured, 0 when watched for hours and nothing sold.
function ns.Measured(s) return s and s.turn ~= nil end
function ns.DoesNotSell(s) return s and s.turn == 0 end

-- Chance a listing of yours sells within a day. Rough; 0.5 when not measured yet.
function ns.PSell(s)
  if not s or s.turn == nil then return 0.5 end
  if s.turn <= 0 then return 0.05 end
  local p = s.turn / (s.turn + max(1, s.qty) * 0.25)
  return max(0.2, min(0.95, p))
end

-- Copper you keep per unit if you post at `price` (default: just under the typical cheapest listing),
-- after the AH fee and the deposits you can expect to lose reposting until it sells
-- ((1-p)/p failed listings on average, capped at 3).
function ns.NetSale(key, s, ctx, price)
  price = price or ns.Undercut(ns.RefPrice(s), ctx)
  local dep = ctx.deposit and ctx.deposit(key) or 0
  local p = ns.PSell(s)
  return floor(price * (100 - ctx.cutPct) / 100 - dep * min(3, (1 - p) / p))
end

-- How many units the market takes in about two days.
function ns.Absorb(s)
  if s and s.turn and s.turn > 0 then return max(1, floor(s.turn * 2)) end
  if ns.DoesNotSell(s) then return 0 end
  return 3
end

-- How many units are worth listing before the market is full.
function ns.Sellable(s)
  if not s or s.turn == nil then return math.huge end
  return floor(s.turn * ns.SATURATED_DAYS)
end

-- Days to sell `mine` units when `ahead` units are listed at or below your price.
function ns.DaysToSell(s, ahead, mine)
  if not s or s.turn == nil then return nil end
  if s.turn <= 0 then return math.huge end
  return (ahead + mine) / s.turn
end

-- Only thin data gets a label; good data needs no badge.
function ns.ConfLabel(c)
  if c and c < 0.4 then return ns.Theme.Color("bad", "few sightings - rough guess") end
  return ""
end

function ns.TrendText(s)
  if not s then return "" end
  if s.trend == 1 then return ns.Theme.Color("warn", "rising") end
  if s.trend == -1 then return ns.Theme.Color("cheap", "falling") end
  return ""
end

-------------------------------------------------------------------- outside prices (e.g. Auctionator)
ns.EXT_MAX_AGE = 3      -- days: an outside price last seen longer ago than this isn't used
ns.EXT_EXTRA_PCT = 15   -- deals priced off an outside price need this much more profit on top of dealPct
ns.EXT_MAX_UNITS = 1    -- and buy at most this many (sales speed is unknown)

-- Stand-in stats for an item ForeverHours hasn't seen enough: one outside price (another addon's
-- latest lowest price), no hour pattern, unknown sales speed. nil if there's no usable price.
function ns.ExternalStats(price, ageDays, source)
  if type(price) ~= "number" or price <= 0 then return nil end
  if type(ageDays) ~= "number" or ageDays > ns.EXT_MAX_AGE then return nil end
  return {
    base = price, low = price, usual = price, min = price, mkt = price, qty = 0, trend = 0,
    nobs = ns.MIN_OBS_FOR_USUAL, days = 1, conf = 0.4, hours = {}, hoursN = {}, noise = 0,
    external = source or "another addon", extAge = ageDays,
  }
end

-- ForeverHours' own stats when there are enough, otherwise the outside price (ctx.external), if any.
function ns.StatsOr(s, ctx, id)
  if s and s.nobs >= ns.MIN_OBS_FOR_USUAL then return s end
  return (ctx and ctx.external and ctx.external(id)) or s
end

-- Reads one item's outside price from Auctionator's public API (Auctionator.API.v1, passed in so this
-- stays testable). Returns stand-in stats, or nil when the API is missing or too old, errors, or has
-- no recent price.
function ns.ReadExternal(api, itemID, source)
  if not (api and type(itemID) == "number") then return nil end
  if type(api.GetAuctionPriceByItemID) ~= "function" or type(api.GetAuctionAgeByItemID) ~= "function" then
    return nil   -- Auctionator older than its "age" API: we can't tell how fresh the price is
  end
  local okP, price = pcall(api.GetAuctionPriceByItemID, "ForeverHours", itemID)
  if not okP then return nil end
  local okA, age = pcall(api.GetAuctionAgeByItemID, "ForeverHours", itemID)
  if not okA then return nil end
  return ns.ExternalStats(price, age, source or "Auctionator")
end

-- "price from Auctionator, seen today" (short: "Auctionator · today"); empty for ForeverHours' own stats.
function ns.ExternalText(source, ageDays, short)
  if not source then return "" end
  ageDays = ageDays or 0
  if short then
    return ns.Theme.Color("warn", ("%s · %s"):format(source, ageDays < 1 and "today" or ("%dd ago"):format(ageDays)))
  end
  local when = ageDays < 1 and "today" or ageDays < 2 and "yesterday" or ("%d days ago"):format(ageDays)
  return ns.Theme.Color("warn", ("price from %s, seen %s"):format(source, when))
end

local function Row(id, s)
  local r = { id = id, usual = s.usual, base = s.base, ref = ns.RefPrice(s), turn = s.turn, nobs = s.nobs,
              qty = s.qty, conf = s.conf, trend = s.trend }
  local pat = ns.Pattern(s)
  if pat then for k, v in pairs(pat) do r[k] = v end end
  return r
end

local function Eligible(s, ctx)
  return ns.RefPrice(s) >= ctx.minPrice and s.nobs >= ns.MIN_OBS_FOR_USUAL
     and not ns.DoesNotSell(s) and (s.turn == nil or s.turn >= ctx.minTurn)
end

-------------------------------------------------------------------- deals
-- Listings ({unitPrice, qty or nil}) you could buy now and resell with dealPct profit after the
-- AH fee and deposit risk, or sell to a vendor for more than they cost. `ladder` = every other
-- listing of the item from a full scan (not yours), used to see the price you'd resell at after
-- buying, and how many units are ahead of you.
function ns.DealFor(id, units, s, ctx, vendorPrice, src, ts, ladder)
  if not s and not (vendorPrice and vendorPrice > 0) then return nil end
  local trusted = s and s.nobs >= ns.MIN_OBS_FOR_USUAL and ns.RefPrice(s) >= ctx.minPrice and (s.conf or 1) >= 0.4
     and not ns.DoesNotSell(s)
  local vend = vendorPrice or 0
  table.sort(units, function(a, b) return a[1] < b[1] end)
  -- one outside price is weaker evidence than ForeverHours' own history: ask for a bigger margin
  local dealPct = ctx.dealPct + ((s and s.external) and ns.EXT_EXTRA_PCT or 0)

  local takenAtHighest = 0
  local function pass(net)
    local maxAH = floor(net * 100 / (100 + dealPct))
    local cap = ns.Absorb(s)
    -- an outside price says nothing about how fast it sells: don't tie up gold in more than one
    if s and s.external then cap = min(cap, ns.EXT_MAX_UNITS) end
    local qty, cost, value, cheapest, highest, exact, ahQty, vendQty = 0, 0, 0, nil, 0, true, 0, 0
    takenAtHighest = 0
    for _, u in ipairs(units) do
      local p, q = u[1], u[2] or 1
      if u[2] == nil then exact = false end
      local take = 0
      if trusted and p <= maxAH and ahQty < cap and net >= vend then
        take = min(q, cap - ahQty); ahQty = ahQty + take
        value = value + net * take
      elseif vend > p then
        take = min(q, 200 - vendQty); vendQty = vendQty + take
        value = value + vend * take
      end
      if take > 0 then
        qty, cost = qty + take, cost + p * take
        if not cheapest or p < cheapest then cheapest = p end
        if p > highest then highest, takenAtHighest = p, 0 end
        if p == highest then takenAtHighest = takenAtHighest + take end
      end
    end
    return qty, cost, value, cheapest, highest, exact, ahQty
  end

  local post = trusted and ns.Undercut(ns.RefPrice(s), ctx) or 0
  local net = trusted and ns.NetSale(id, s, ctx, post) or 0
  local qty, cost, value, cheapest, highest, exact, ahQty = pass(net)
  if qty == 0 then return nil end
  local ahead
  if ahQty > 0 and ladder then
    -- after you buy, the cheapest listing you DIDN'T buy sets the price you compete with: units left
    -- at the price you stopped at, or else the next listing above it. A lower resale price can mean
    -- buying fewer, which leaves cheaper listings behind, so repeat until it settles.
    while ahQty > 0 do
      local nextP, atHighest = nil, 0
      for _, u in ipairs(ladder) do
        if u[1] == highest then atHighest = atHighest + u[2] end
        if u[1] > highest and (not nextP or u[1] < nextP) then nextP = u[1] end
      end
      if atHighest > takenAtHighest then nextP = highest end
      local lower = nextP and nextP < ns.RefPrice(s) and ns.Undercut(nextP, ctx) or post
      if lower >= post then break end
      post = lower
      net = ns.NetSale(id, s, ctx, post)
      qty, cost, value, cheapest, highest, exact, ahQty = pass(net)
      if qty == 0 then return nil end
    end
    ahead = 0   -- you post just under the next listing, so nobody is ahead of you
  end
  if value <= cost then return nil end
  local days = ahQty > 0 and ns.DaysToSell(s, ahead or 0, ahQty) or nil
  if days and days > ns.SATURATED_DAYS then return nil end   -- you'd sit on it for a week
  local d = {
    id = id, src = src, ts = ts, price = cheapest, qty = qty, exact = exact, cost = cost,
    profit = value - cost, vendor = ahQty == 0, vendorPrice = vend, resale = net, post = post,
    usual = s and s.usual or 0, ref = s and ns.RefPrice(s) or 0, turn = s and s.turn, conf = s and s.conf,
    trend = s and s.trend, daysToSell = days, external = s and s.external, extAge = s and s.extAge,
    discount = s and ns.RefPrice(s) > 0 and floor(100 - cheapest * 100 / ns.RefPrice(s) + 0.5) or nil,
  }
  if s then
    local pat = ns.Pattern(s)
    if pat then for k, v in pairs(pat) do d[k] = v end end
  end
  return d
end

-------------------------------------------------------------------- posting price
-- From the listings you last saw (not yours): just under the cheapest, unless it's a lone cheap listing
-- well under normal - then post just under the next price instead of racing it down.
-- Returns price, reason, hold (everything listed is very cheap), stale (no recent listings).
function ns.PostPrice(s, ladder, liveMin, ctx)
  local cap = ns.RoundPrice(1.2 * max(ns.RefPrice(s), s.usual or 0), ctx)   -- never value above ~normal
  local function capped(p, why)
    if p > cap then return cap, "capped near normal price" end
    return p, why
  end
  local prices = {}
  if ladder then for _, u in ipairs(ladder) do prices[#prices + 1] = u[1] end end
  if liveMin then prices[#prices + 1] = liveMin end
  table.sort(prices)
  local ref = ns.RefPrice(s)
  local lowest = prices[1]
  if not lowest then return ns.Undercut(ref, ctx), "no recent prices - scan first", false, true end
  if lowest >= ref * 0.85 then return capped(ns.Undercut(lowest, ctx), ns.UndercutText(ctx, lowest) .. " the cheapest") end
  for i = 2, #prices do
    if prices[i] >= ref * 0.85 then return capped(ns.Undercut(prices[i], ctx), "ignoring very cheap listing(s)") end
  end
  return ns.Undercut(ref, ctx), "everything listed is very cheap", true
end

-- Units listed at or below your price (you normally post just under the cheapest, so usually 0).
function ns.UnitsAhead(ladder, price)
  if not ladder then return 0 end
  local n = 0
  for _, u in ipairs(ladder) do if u[1] <= price then n = n + u[2] end end
  return n
end

-------------------------------------------------------------------- my bags
-- bag = { {id=, count=, vendor=}, ... }
function ns.BuildSell(bag, stats, ctx)
  local out, total = {}, 0
  local cur = ns.CurrentUTCHour(ctx.now)
  for _, b in ipairs(bag) do
    local s = ns.StatsOr(stats[b.id], ctx, b.id)
    local vendor = (b.vendor or 0) * b.count
    if s and s.nobs >= ns.MIN_OBS_FOR_USUAL then
      local r = Row(b.id, s)
      r.count, r.vendorEach = b.count, b.vendor or 0
      r.external, r.extAge = s.external, s.extAge
      local ladder = ctx.ladder and ctx.ladder[b.id]
      local live = ctx.live and ctx.live[b.id]
      local hold
      r.goodHour = r.highPct and s.hours[cur] and s.hours[cur] >= r.highPct - 3 or false   -- only if this hour is known
      r.post, r.postWhy, hold, r.stale = ns.PostPrice(s, ladder, live and ctx.now - live.ts <= 3600 and live.price or nil, ctx)
      r.ahEach = ns.NetSale(b.id, s, ctx, r.post)
      r.days = ns.DaysToSell(s, ns.UnitsAhead(ladder, r.post), b.count)
      -- only as many as the market takes in SATURATED_DAYS days count at the auction price; the rest is
      -- worth what a vendor pays. Unknown sales speed: all of them count, marked as an estimate.
      r.sellable = min(b.count, ns.Sellable(s))
      r.estimate = s.turn == nil or s.external ~= nil
      r.value = max(r.ahEach, r.vendorEach) * r.sellable + r.vendorEach * (b.count - r.sellable)
      if r.vendorEach > 0 and r.vendorEach >= r.ahEach then
        r.advice = "vendor"
      elseif ns.DoesNotSell(s) then
        r.advice = "nosale"
      elseif r.days and r.days > ns.SATURATED_DAYS then
        r.advice = "saturated"
      elseif hold then
        r.advice = "hold"
      elseif r.highH and s.hours[cur] and s.hours[cur] < r.highPct - 3 then
        r.advice, r.adviceH = "wait", r.highH
      else
        r.advice = "now"
      end
      total = total + r.value
      r.score = r.value
      out[#out + 1] = r
    else
      total = total + vendor
      out[#out + 1] = { id = b.id, count = b.count, vendorEach = b.vendor or 0, nodata = true, score = vendor - 1e9 }
    end
  end
  table.sort(out, function(a, b) return a.score > b.score end)
  return out, total
end

-- Your auctions that someone has undercut. mine = { {key=, unit=, qty=}, ... }
function ns.BuildUndercut(mine, stats, ctx)
  local out = {}
  for _, a in ipairs(mine or {}) do
    local ladder = ctx.ladder and ctx.ladder[a.key]
    local live = ctx.live and ctx.live[a.key]
    local cheapest
    if ladder and ladder[1] then cheapest = ladder[1][1] end
    if live and ctx.now - live.ts <= 3600 and (not cheapest or live.price < cheapest) and live.price < a.unit then
      cheapest = live.price
    end
    if cheapest and cheapest < a.unit then
      local s = stats[a.key]
      local r = s and Row(a.key, s) or { id = a.key }
      r.undercut, r.mine, r.cheapest, r.count = true, a.unit, cheapest, a.qty
      r.score = 1e12 + (a.unit - cheapest) * a.qty
      out[#out + 1] = r
    end
  end
  return out
end

-- Your active auctions as { {key=, unit=, qty=}, ... }. api is C_AuctionHouse (or a fake in tests),
-- keyOf(auction) gives the item key, activeStatus is Enum.AuctionStatus.Active (0 if unknown).
-- buyoutAmount on an owned auction is the price per unit for every item, commodity or not, the same
-- unit as item and commodity search results (Auctionator reads it the same way). Only the full scan
-- (GetReplicateItemInfo) gives a price for the whole auction.
function ns.ReadOwnedAuctions(api, keyOf, activeStatus)
  local list = {}
  local n = api and api.GetNumOwnedAuctions and api.GetNumOwnedAuctions() or 0
  for i = 1, n do
    local a = api.GetOwnedAuctionInfo(i)
    local active = a and (a.status == 0 or a.status == activeStatus)
    if active and a.buyoutAmount and a.buyoutAmount > 0 and a.quantity and a.quantity > 0 then
      local key = keyOf(a)
      if key then list[#list + 1] = { key = key, unit = a.buyoutAmount, qty = a.quantity } end
    end
  end
  return list
end

-------------------------------------------------------------------- shopping list (starred items)
function ns.BuildShop(watch, stats, ctx)
  local out, cur, limit = {}, ns.CurrentUTCHour(ctx.now), 100 - ctx.buyPct
  for key in pairs(watch) do
    local s = stats[key]
    if s then
      local r = Row(key, s)
      for k = 0, ctx.lookahead do
        local p = s.hours[(cur + k) % 24]
        if p and p <= limit and (not r.whenPct or p < r.whenPct) then r.when, r.whenH, r.whenPct = k, (cur + k) % 24, p end
      end
      local nowP = NowPrice(key, s, ctx)
      r.nowPrice = nowP
      local ref = ns.RefPrice(s)
      r.nowPct = nowP and ref > 0 and floor(nowP * 100 / ref + 0.5) or nil
      r.cheapNow = r.nowPct and r.nowPct <= limit
      r.score = (r.cheapNow and 3 or r.whenH and 2 or 1) * 1e9 - (r.nowPct or 100)
      out[#out + 1] = r
    else
      out[#out + 1] = { id = key, unknown = true, score = 0 }
    end
  end
  table.sort(out, function(a, b) return a.score > b.score end)
  return out
end

-------------------------------------------------------------------- farming
function ns.BuildFarm(stats, ctx, pause)
  local out = {}
  for id, s in pairs(stats) do
    if pause then pause() end
    local gatherable = not ctx.isGatherable or ctx.isGatherable(id)
    if gatherable and ns.RefPrice(s) >= ctx.minPrice and s.nobs >= ns.MIN_OBS_FOR_USUAL
       and s.turn and s.turn >= max(0.5, ctx.minTurn) then
      local r = Row(id, s)
      r.each = ns.NetSale(id, s, ctx)
      -- what one seller can realistically move: a quarter of the market, at most ~2 days' absorption
      r.share = max(1, min(s.turn * 0.25, ns.Absorb(s)))
      r.perDay = floor(r.each * r.share)
      r.score = r.perDay * (s.conf or 1)
      if r.each > 0 then out[#out + 1] = r end
    end
  end
  ns.Sort(out, function(a, b) return a.score > b.score end, pause)
  return out
end

-------------------------------------------------------------------- flip (advanced)
function ns.BuildFlip(stats, ctx, pause)
  local out = {}
  for id, s in pairs(stats) do
    if pause then pause() end
    if Eligible(s, ctx) and s.turn and s.turn >= 1 then
      local r = Row(id, s)
      if r.lowH then
        r.net = ns.NetSale(id, s, ctx, ns.Undercut(r.highPrice, ctx)) - r.lowPrice
        if r.net > 0 and r.gapPct >= ctx.flipPct then
          r.netPct = floor(r.net * 100 / max(1, r.lowPrice) + 0.5)
          r.score = r.net * min(s.turn, 50) * (s.conf or 1)
          out[#out + 1] = r
        end
      end
    end
  end
  ns.Sort(out, function(a, b) return a.score > b.score end, pause)
  return out
end

-------------------------------------------------------------------- getting started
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

-- One short line about how much history there is, and a level.
function ns.HistoryNotes(sum)
  if not sum or sum.hours == 0 then
    return { "No prices yet. Open the AH and press Scan." }, "none"
  end
  if sum.hours < ns.MIN_OBS_FOR_USUAL then
    return { ("Still learning prices (%d of %d hours seen). Scan at different times."):format(sum.hours, ns.MIN_OBS_FOR_USUAL) }, "thin"
  end
  if sum.readyHours < ns.MIN_HOURS_FOR_PATTERN then
    return { ("Best hours not known yet (%d of %d). Scan at the same times on different days."):format(sum.readyHours, ns.MIN_HOURS_FOR_PATTERN) }, "nohours"
  end
  if sum.readyHours < 24 then
    return { ("Best hours known for %d of 24 hours."):format(sum.readyHours) }, "partial"
  end
  return {}, "full"
end

return ns
