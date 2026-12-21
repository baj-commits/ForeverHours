-- ForeverHours: the one place that decides what price to post at and what posting costs.
-- Pure Lua (testable outside WoW). Created by Baj.
--   ctx.step      smallest price step the auction house takes: 1 copper, or 100 where only silver is allowed
--   ctx.undercut  { mode = "step" | "percent" | "fixed" | "match", value = n }; nil = one step under
local _, ns = ...
ns = ns or {}

local floor, max, ceil = math.floor, math.max, math.ceil

-- Round down to a price the auction house accepts.
function ns.RoundPrice(price, ctx)
  local step = ctx and ctx.step or 1
  return max(step, floor(price / step) * step)
end

-- The price to post at when the cheapest listing you compete with is `price`.
function ns.Undercut(price, ctx)
  local step = ctx and ctx.step or 1
  local rule = ctx and ctx.undercut
  local mode, value = rule and rule.mode or "step", rule and rule.value or 0
  if mode == "match" then return ns.RoundPrice(price, ctx) end
  local target = price
  if mode == "percent" then target = price * (100 - value) / 100
  elseif mode == "fixed" then target = price - value end
  -- always at least one step under, so "1%" of a tiny price still undercuts
  return max(step, math.min(floor(target / step) * step, (ceil(price / step) - 1) * step))
end

-- The undercut in words: "1c under". price = what is being undercut (at the lowest possible price nothing
-- can go under it).
function ns.UndercutText(ctx, price)
  local step = ctx and ctx.step or 1
  local rule = ctx and ctx.undercut
  local mode, value = rule and rule.mode or "step", rule and rule.value or 0
  if mode == "match" or price and ns.Undercut(price, ctx) >= price then return "matching" end
  if mode == "percent" and value > 0 then return value .. "% under" end
  local by = mode == "fixed" and max(step, value) or step
  if by >= 10000 and by % 10000 == 0 then return floor(by / 10000) .. "g under" end
  if by >= 100 and by % 100 == 0 then return floor(by / 100) .. "s under" end
  return by .. "c under"
end

-- Deposit for one unit when the game can't be asked (the item isn't in your bags): a share of the vendor
-- price that doubles with each longer duration (12, 24 and 48 hours). `rate` is the 12-hour share seen in
-- real answers from the game, when there have been any.
ns.DEPOSIT_RATE = 0.15
ns.DURATION_FACTOR = { 1, 2, 4 }
function ns.DepositEstimate(vendor, duration, neutral, rate)
  return floor((vendor or 0) * (rate or ns.DEPOSIT_RATE * (neutral and 5 or 1)) * (ns.DURATION_FACTOR[duration] or 2))
end

return ns
