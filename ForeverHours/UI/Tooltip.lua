-- ForeverHours: price lines on item tooltips. Created by Baj.
local _, ns = ...

local floor, format = math.floor, string.format
local GOOD, BAD, WARN, DIM = ns.GOOD, ns.BAD, ns.WARN, ns.DIM
local Money, Pct, HourText = ns.Money, ns.Pct, ns.HourText
local TipLine, TipPair = ns.UI.TipLine, ns.UI.TipPair

function ns.AddHourLines(tooltip, id, full)
  local ok, s = pcall(function() return ns.Store():Stats(id, ns.Now()) end)
  s = ok and s
  if not s then return end
  local now = ns.Now()
  TipLine(tooltip, " ")
  local trend = ns.TrendText(s)
  TipPair(tooltip, ns.CYAN .. "ForeverHours|r", "normally " .. Money(ns.RefPrice(s)) .. (trend ~= "" and "  " .. trend or ""))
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
      pcall(ns.AddHourLines, tooltip, key, false)
    end
  end)
end
