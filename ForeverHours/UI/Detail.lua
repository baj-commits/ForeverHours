-- ForeverHours: one item in detail: what's normal, the last 14 days, and the best hours. Created by Baj.
local _, ns = ...

local K, T = ns.UI, ns.Theme
local HourText = ns.HourText

-- "buy now", "wait until 03:00"... for a BuyVerdict (or a search result judged by ns.Judge)
function ns.VerdictText(v, now)
  if v.verdict == "now" then return T.Color("good", "Buy now")
  elseif v.verdict == "wait" then return T.Color("warn", "Wait until " .. HourText(v.hour, now))
  elseif v.verdict == "high" then return T.Color("bad", "Above normal")
  elseif v.verdict == "fair" then return T.Color("text", "Fair price") end
  return T.Color("muted", "Not enough data")
end

-- width x 118. :Set(key, stats) fills it, :Set(nil) empties it. :Fill(h) gives it
-- another height and leaves out the line about the hours.
function ns.ItemChart(parent, width)
  local f = K.New("Frame", parent)
  local Money = f.native and ns.Coins or ns.Money
  f:SetSize(width, 118)
  function f:Fill(h) self:SetHeight(h) self.chart:SetHeight(h - 18) self.hours:Hide() end
  f.chart = K.PriceChart(f, width, 76)
  f.chart:SetPoint("TOPLEFT")
  local cell = math.floor(width / 24)
  f.bar = K.HourBar(f, cell, 6)
  f.bar:SetPoint("TOPLEFT", f.chart, "BOTTOMLEFT", 0, -8)
  f.hours = K.Line(f, "tiny", "muted")
  f.hours:SetPoint("TOPLEFT", f.bar, "BOTTOMLEFT", 0, -4)
  f.hours:SetWidth(width)
  function f:Set(key, s)
    local now = ns.Now()
    self.chart:Draw(key and ns.Store():Days(key, now) or nil, Money)
    self.bar:Paint(s, now)
    local pat = s and ns.Pattern(s)
    if pat and pat.gapPct >= 3 then
      local low, high = T.Color("cheap", HourText(pat.lowH, now)), T.Color("dear", HourText(pat.highH, now))
      ns.UI.Fit(self.hours, ("Next 24 h: cheapest %s %s, priciest %s %s"):format(low, Money(pat.lowPrice), high, Money(pat.highPrice)),
        ("Cheapest %s %s, priciest %s %s"):format(low, Money(pat.lowPrice), high, Money(pat.highPrice)), ("Cheapest %s, priciest %s"):format(low, high))
    elseif pat then self.hours:SetText("Next 24 h: about the same price all day")
    else self.hours:SetText(key and "Best hours: still learning" or "") end
  end
  return f
end

-- What's normal for an item, in one or two short lines.
function ns.NormalText(s)
  if not s then return T.Color("muted", "Normal price: not enough data yet") end
  if s.nobs < ns.MIN_OBS_FOR_USUAL then
    return T.Color("muted", ("Normal price: seen at only %d of %d hours needed"):format(s.nobs, ns.MIN_OBS_FOR_USUAL))
  end
  local bits = { "Normally " .. ns.Coins(ns.RefPrice(s)) }
  local trend = ns.TrendText(s)
  if trend ~= "" then bits[#bits + 1] = trend end
  if s.external then bits[#bits + 1] = ns.ExternalText(s.external, s.extAge, true)
  elseif s.turn == 0 then bits[#bits + 1] = T.Color("warn", "hardly sells")
  elseif s.turn then bits[#bits + 1] = T.Color("muted", ("~%s sell a day"):format(ns.Count(s.turn))) end
  local conf = ns.ConfLabel(s.conf)
  if conf ~= "" and not s.external then bits[#bits + 1] = conf end
  return table.concat(bits, "  ·  ")
end

-- A tooltip for an item in one of our tables.
function ns.ItemTip(owner, key, link)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if link then GameTooltip:SetHyperlink(link) else GameTooltip:SetItemByID(ns.ItemIDOf(key)) end
  GameTooltip:Show()
end

-- icon, r, g, b for a table's item column
function ns.ItemLook(icon, quality)
  local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
  if c then return icon or 134400, c.r, c.g, c.b end
  return icon or 134400
end
