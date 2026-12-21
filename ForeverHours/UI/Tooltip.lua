-- ForeverHours: price lines on item tooltips. Created by Baj.
local _, ns = ...

local floor, format = math.floor, string.format
local GOOD, BAD, WARN, DIM = ns.GOOD, ns.BAD, ns.WARN, ns.DIM
local Money, Pct, HourText = ns.Money, ns.Pct, ns.HourText
local TipLine, TipPair = ns.UI.TipLine, ns.UI.TipPair

-- The newest lowest price we know for an item, and when it was seen.
function ns.LastPrice(id)
  local live, r = ns.live[id], ns.Store():Head(id)
  if live and (not r or live.ts >= (r.lt or 0)) then return live.price, live.ts end
  if r and (r.lm or 0) > 0 then return r.lm, r.lt end
end

local function PriceLines(tooltip, id, count, now)
  local price, seen = ns.LastPrice(id)
  local vendor = ns.VendorPrice(id) or 0
  if price then TipPair(tooltip, "Auction price " .. DIM .. "(" .. ns.Ago(seen, now) .. ")|r", Money(price)) end
  if vendor > 0 then TipPair(tooltip, "Vendor pays", Money(vendor)) end
  if count and count > 1 and IsShiftKeyDown() then
    if price then TipPair(tooltip, ("Auction, all %d"):format(count), Money(price * count)) end
    if vendor > 0 then TipPair(tooltip, ("Vendor, all %d"):format(count), Money(vendor * count)) end
  end
end

-- full: with every hour of the day (our own window). count: how many are in the stack, if known.
function ns.AddHourLines(tooltip, id, full, count)
  local ok, s = pcall(function() return ns.Store():Stats(id, ns.Now()) end)
  s = ok and s
  local now = ns.Now()
  if not s or s.nobs < ns.MIN_OBS_FOR_USUAL then
    if ns.LastPrice(id) then
      TipLine(tooltip, " ")
      TipPair(tooltip, ns.CYAN .. "ForeverHours|r", DIM .. "normal price not known yet|r")
      PriceLines(tooltip, id, count, now)
    end
    return
  end
  TipLine(tooltip, " ")
  local trend = ns.TrendText(s)
  TipPair(tooltip, ns.CYAN .. "ForeverHours|r", "normally " .. Money(ns.RefPrice(s)) .. (trend ~= "" and "  " .. trend or ""))
  PriceLines(tooltip, id, count, now)
  local pat = ns.Pattern(s)
  if pat and pat.gapPct < 3 then
    TipLine(tooltip, DIM .. "Same price all day" .. "|r")
  elseif pat then
    TipPair(tooltip, GOOD .. "Cheapest at " .. HourText(pat.lowH, now) .. "|r", Money(pat.lowPrice) .. "  " .. Pct(pat.lowPct))
    TipPair(tooltip, BAD .. "Priciest at " .. HourText(pat.highH, now) .. "|r", Money(pat.highPrice) .. "  " .. Pct(pat.highPct))
    TipPair(tooltip, DIM .. "Daily swing|r", WARN .. pat.gapPct .. "%|r")
    if full then
      local hrs = {}
      for h = 0, 23 do if s.hours[h] then hrs[#hrs + 1] = h end end
      table.sort(hrs, function(a, b) return s.hours[a] < s.hours[b] end)
      TipLine(tooltip, DIM .. "Typical cheapest price by hour (your time):|r")
      for i = 1, #hrs, 2 do
        local a, b = hrs[i], hrs[i + 1]
        local function cell(h) return format("%s  %s %s", HourText(h, now), Money(floor(s.base * s.hours[h] / 100 + 0.5)), DIM .. Pct(s.hours[h]) .. "|r") end
        TipPair(tooltip, cell(a), b and cell(b) or "")
      end
    end
  else
    TipLine(tooltip, DIM .. "Best hours: still learning" .. "|r")
  end
  if s.turn and s.turn > 0 then TipPair(tooltip, DIM .. "Sells per day (approx.)|r", DIM .. "~" .. s.turn .. "|r")
  elseif s.turn == 0 then TipLine(tooltip, DIM .. "Hardly sells here (nothing sold while watched)|r") end
  if ns.ConfLabel(s.conf) ~= "" then TipLine(tooltip, ns.ConfLabel(s.conf)) end
end

if TooltipDataProcessor and Enum and Enum.TooltipDataType then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
    local owner = tooltip.GetOwner and tooltip:GetOwner()
    if owner and owner.isForeverHoursRow then return end
    if not data or type(data.id) ~= "number" or (tooltip.IsForbidden and tooltip:IsForbidden()) then return end
    if ForeverHoursDB and ForeverHoursDB.houses and ns.Setting("tooltip") then
      local key = data.id
      if tooltip.GetItem then
        local ok, _, link = pcall(tooltip.GetItem, tooltip)
        if ok and link then key = ns.KeyFromLink(link) or key end
      end
      -- how many are in this stack, when it's one of yours
      local loc = data.guid and C_Item.GetItemLocation and ns.Ask(C_Item.GetItemLocation, data.guid)
      local count = loc and ns.Ask(C_Item.GetStackCount, loc)
      pcall(ns.AddHourLines, tooltip, key, false, count)
    end
  end)
end
