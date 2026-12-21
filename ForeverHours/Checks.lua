-- ForeverHours: second opinions. Warnings before you post or buy, whether now is a good time to buy, and
-- whether an undercut auction is worth cancelling. Pure Lua. Created by Baj.
local _, ns = ...
ns = ns or {}

local floor, max, min, huge = math.floor, math.max, math.min, math.huge

ns.LOW_POST = 0.5       -- posting under this share of normal gets a warning
ns.DIGIT = 7            -- this many times off normal looks like a missing or extra digit
ns.HIGH_BUY = 1.5       -- buying above this many times normal gets a warning

local function Trusted(s) return s and s.nobs >= ns.MIN_OBS_FOR_USUAL and ns.RefPrice(s) > 0 end

-- Reasons to think twice about posting at `price` each. { { kind, text }, ... }, worst first; empty = fine.
-- money = function that writes copper as text
function ns.PostWarnings(price, s, vendor, ctx, money)
  local out = {}
  if Trusted(s) then
    local ref = ns.RefPrice(s)
    if price * ns.DIGIT <= ref then
      out[#out + 1] = { "digit", ("%s is far below the normal %s. Is a digit missing?"):format(money(price), money(ref)) }
    elseif price >= ref * ns.DIGIT then
      out[#out + 1] = { "digit", ("%s is far above the normal %s. Is there a digit too many?"):format(money(price), money(ref)) }
    elseif price < ref * ns.LOW_POST then
      out[#out + 1] = { "low", ("That's %d%% under the normal price of %s."):format(floor(100 - price * 100 / ref + 0.5), money(ref)) }
    end
  end
  if vendor and vendor > 0 and price * (100 - ctx.cutPct) / 100 < vendor then
    out[#out + 1] = { "vendor", ("After the auction fee you'd get less than the %s a vendor pays."):format(money(vendor)) }
  end
  return out
end

function ns.BuyWarnings(unit, s, _, money)
  if not Trusted(s) then return {} end
  local ref = max(ns.RefPrice(s), s.usual or 0)
  if unit >= ref * ns.DIGIT then
    return { { "digit", ("%s each is about %d times the normal %s."):format(money(unit), floor(unit / ref + 0.5), money(ref)) } }
  elseif unit > ref * ns.HIGH_BUY then
    return { { "high", ("That's %d%% above the normal price of %s."):format(floor(unit * 100 / ref - 100 + 0.5), money(ref)) } }
  end
  return {}
end

-------------------------------------------------------------------- is now a good time to buy?
-- verdict: "now" (cheap), "wait" (usually clearly cheaper soon), "fair", "high", "unknown"
-- pct = the price as a percentage of normal; hour, hourPct = the cheaper hour to wait for
function ns.BuyVerdict(s, price, ctx)
  if not price or not Trusted(s) then return { verdict = "unknown", rank = 5 } end
  local ref = ns.RefPrice(s)
  local pct = floor(price * 100 / ref + 0.5)
  local v = { pct = pct, estimate = s.external ~= nil }
  local pat = ns.Pattern(s)
  if pct <= 100 - ctx.buyPct then
    v.verdict, v.rank = "now", 1
  else
    if pat and not pat.flat then
      local cur = ns.CurrentUTCHour(ctx.now)
      for k = 1, 23 do
        local h = (cur + k) % 24
        local p = s.hours[h]
        -- worth waiting for: a cheap hour, and at least 10 points under today's price
        if p and p <= 100 - ctx.buyPct / 2 and p <= pct - 10 and (not v.hourPct or p < v.hourPct) then v.hour, v.hourPct, v.wait = h, p, k end
      end
    end
    if v.hour then v.verdict, v.rank = "wait", 3
    elseif pct >= 130 then v.verdict, v.rank = "high", 4
    else v.verdict, v.rank = "fair", 2 end
  end
  return v
end

-------------------------------------------------------------------- your undercut auctions
-- a = { unit, qty, left = seconds until it runs out (or nil), cost = fee for cancelling }
-- ladder = other players' listings, cheapest first (nil = not checked yet)
-- Returns { state, by, ahead, cheapest, days, why, repost }
--   state: "unknown" (not checked), "ok" (still cheapest), "leave" (undercut, but better left up),
--          "cancel" (undercut: cancel and post again)
function ns.CancelAdvice(a, ladder, s, ctx, vendor)
  if not ladder then return { state = "unknown" } end
  local cheapest, ahead = nil, 0
  for _, u in ipairs(ladder) do
    if u[1] < a.unit then ahead, cheapest = ahead + u[2], min(cheapest or huge, u[1]) end
  end
  if not cheapest then return { state = "ok", by = 0, ahead = 0 } end
  local r = { by = a.unit - cheapest, ahead = ahead, cheapest = cheapest }
  local leftDays = (a.left or 86400) / 86400
  if s and s.turn and s.turn > 0 then r.days = ahead / s.turn end
  if Trusted(s) then
    local price = ns.PostPrice(s, ladder, nil, ctx)
    r.repost = price
    -- posting again at the price we'd suggest gains nothing
    if price >= a.unit then
      r.state, r.why = "leave", "the cheaper ones are far under normal and should go quickly"
      return r
    end
    if vendor and vendor > 0 and price * (100 - ctx.cutPct) / 100 <= vendor then
      r.state, r.why = "leave", "posting again would earn less than a vendor pays"
      return r
    end
    -- What each choice should bring in. Posting again costs the price cut, a new deposit and any fee.
    local deposit = ctx.deposit and ctx.deposit(a.key) or 0
    r.lose = floor((a.unit - price) * (100 - ctx.cutPct) / 100 * a.qty + deposit * a.qty + (a.cost or 0))
    if r.days and r.days <= min(0.5, leftDays * 0.5) then
      r.state, r.why = "leave", "the cheaper ones should sell well before yours runs out"
      return r
    end
    if s.turn == 0 then
      r.state, r.why = "leave", "this hardly sells here, so posting again only costs another deposit"
      return r
    end
  end
  r.state = "cancel"
  return r
end

return ns
