-- ForeverHours: price lines on item tooltips. Created by Baj.
local _, ns = ...

local floor, format = math.floor, string.format
local GOOD, BAD, WARN, DIM = ns.GOOD, ns.BAD, ns.WARN, ns.DIM
local Money, Pct, HourText = ns.Money, ns.Pct, ns.HourText

function ns.AddHourLines(tooltip, id, full)
  local ok, s = pcall(function() return ns.Store():Stats(id, ns.Now()) end)
  s = ok and s
  if not s then return end
  local now = ns.Now()
  tooltip:AddLine(" ")
  local trend = ns.TrendText(s)
  tooltip:AddDoubleLine("|cff4fc3f7ForeverHours|r", "normally " .. Money(ns.RefPrice(s)) .. (trend ~= "" and "  " .. trend or ""), 1, 1, 1, 1, 1, 1)
  local pat = ns.Pattern(s)
  if pat and pat.gapPct < 3 then
    tooltip:AddLine(DIM .. "Same price all day" .. "|r")
  elseif pat then
    tooltip:AddDoubleLine(GOOD .. "Cheapest at " .. HourText(pat.lowH, now) .. "|r", Money(pat.lowPrice) .. "  " .. Pct(pat.lowPct), 1, 1, 1, 1, 1, 1)
    tooltip:AddDoubleLine(BAD .. "Priciest at " .. HourText(pat.highH, now) .. "|r", Money(pat.highPrice) .. "  " .. Pct(pat.highPct), 1, 1, 1, 1, 1, 1)
    tooltip:AddDoubleLine(DIM .. "Daily swing|r", WARN .. pat.gapPct .. "%|r", 1, 1, 1, 1, 1, 1)
    if full then
      local hrs = {}
      for h = 0, 23 do if s.hours[h] then hrs[#hrs + 1] = h end end
      table.sort(hrs, function(a, b) return s.hours[a] < s.hours[b] end)
      tooltip:AddLine(DIM .. "Typical cheapest price by hour (your time):|r")
      for i = 1, #hrs, 2 do
        local a, b = hrs[i], hrs[i + 1]
        local function cell(h) return format("%s  %s %s", HourText(h, now), Money(floor(s.base * s.hours[h] / 100 + 0.5)), DIM .. Pct(s.hours[h]) .. "|r") end
        tooltip:AddDoubleLine(cell(a), b and cell(b) or "", 1, 1, 1, 1, 1, 1)
      end
    end
  else
    tooltip:AddLine(DIM .. "Best hours: still learning" .. "|r")
  end
  if s.turn and s.turn > 0 then tooltip:AddDoubleLine(DIM .. "Sells per day (approx.)|r", DIM .. "~" .. s.turn .. "|r", 1, 1, 1, 1, 1, 1)
  elseif s.turn == 0 then tooltip:AddLine(DIM .. "Hardly sells here (nothing sold while watched)|r") end
  if ns.ConfLabel(s.conf) ~= "" then tooltip:AddLine(ns.ConfLabel(s.conf)) end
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
