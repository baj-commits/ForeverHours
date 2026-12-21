-- ForeverHours: one row of a list, and what it says on each tab. Created by Baj.
local _, ns = ...

local floor, format = math.floor, string.format
local GOOD, BAD, WARN, DIM = ns.GOOD, ns.BAD, ns.WARN, ns.DIM
local Money, HourText, Days = ns.Money, ns.HourText, ns.Days
local K, T = ns.UI, ns.Theme
local ROW_H = 50
ns.ROW_H = ROW_H

local function RowTooltip(row)
  local r = row.data
  if not r then return end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  if GameTooltip.SetItemByID then GameTooltip:SetItemByID(ns.ItemIDOf(r.id)) end
  ns.AddHourLines(GameTooltip, r.id, true, r.count)
  if r.craft then
    K.TipLine(GameTooltip, " ")
    ns.PartLines(GameTooltip, r)
  end
  K.TipLine(GameTooltip, DIM .. "Click: find it in the AH  ·  star: add to shopping list  ·  Shift-click: link|r")
  GameTooltip:Show()
end

function ns.CreateRow(parent, i)
  local row = CreateFrame("Button", nil, parent)
  row.isForeverHoursRow = true
  row:SetHeight(ROW_H)
  row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
  row:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
  row.bg = K.Tex(row, "BACKGROUND", i % 2 == 0 and "stripe" or "window")
  row.bg:SetAllPoints()
  row.hl = K.Tex(row, "HIGHLIGHT", "accent", 0.08)
  row.hl:SetAllPoints()

  row.iconBorder = K.Tex(row, "ARTWORK", "border")
  row.iconBorder:SetSize(36, 36)
  row.iconBorder:SetPoint("LEFT", 10, 0)
  row.icon = row:CreateTexture(nil, "OVERLAY")
  row.icon:SetSize(34, 34)
  row.icon:SetPoint("CENTER", row.iconBorder)
  row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

  row.name = K.Font(row, "title")
  row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 56, -4)
  row.name:SetWidth(330)
  row.name:SetWordWrap(false)
  row.line2 = K.Font(row, "small")
  row.line2:SetPoint("TOPLEFT", row, "TOPLEFT", 56, -21)
  row.line2:SetWidth(330)
  row.line2:SetWordWrap(false)
  row.strip = K.HourBar(row)
  row.strip:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 56, 4)
  row.stripNote = K.Font(row, "tiny", "muted")
  row.stripNote:SetPoint("LEFT", row.strip, "RIGHT", 6, 0)
  row.stripNote:SetWidth(150)
  row.stripNote:SetWordWrap(false)

  row.value = K.Font(row, "big", "text", "RIGHT")
  row.value:SetPoint("TOPRIGHT", -14, -8)
  row.valueSub = K.Font(row, "tiny", "muted", "RIGHT")

  row.find = K.Button(row, 46, "Find")
  row.find:SetHeight(18)
  row.find:SetPoint("BOTTOMRIGHT", -14, 6)
  row.find:SetScript("OnClick", function() if row.data then ns.SearchAH(row.data.id) end end)
  row.valueSub:ClearAllPoints()
  row.valueSub:SetPoint("RIGHT", row.find, "LEFT", -8, 0)
  row.valueSub:SetWidth(270)
  row.valueSub:SetWordWrap(false)
  row.value:SetWidth(270)
  row.value:SetWordWrap(false)
  -- watch star
  row.star = CreateFrame("Button", nil, row)
  row.star:SetSize(16, 16)
  row.star:SetPoint("TOPRIGHT", -14, -6)
  row.star.t = K.Font(row.star, "big")
  row.star.t:SetPoint("CENTER")
  row.star:SetScript("OnClick", function() if row.data then ns.ToggleWatch(row.data.id) end end)
  row.star:SetScript("OnEnter", function(b)
    GameTooltip:SetOwner(b, "ANCHOR_LEFT")
    GameTooltip:SetText("Star: add to your Shopping list (the sniper checks starred items first)")
    GameTooltip:Show()
  end)
  row.star:SetScript("OnLeave", function() GameTooltip:Hide() end)
  row.value:ClearAllPoints()
  row.value:SetPoint("TOPRIGHT", row.star, "TOPLEFT", -6, -1)

  row:SetScript("OnEnter", RowTooltip)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  row:SetScript("OnClick", function(self)
    local r = self.data
    if not r then return end
    if IsAltKeyDown and IsAltKeyDown() then
      local on = ns.ToggleWatch(r.id)
      ns.Print((on and "added to your shopping list: " or "removed from your shopping list: ") .. (ns.ItemName(r.id) or ("item " .. r.id)))
    elseif IsModifiedClick and IsModifiedClick("CHATLINK") then
      local _, link = C_Item.GetItemInfo(ns.ItemIDOf(r.id))
      local insert = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
      if link and insert then insert(link) end
    else
      ns.SearchAH(r.id)
    end
  end)
  return row
end

-- Why something is on the "Right now" screen.
local WHY = {
  deals = function(r) return r.vendor and "a vendor pays more than it costs"
    or format("%s, %s", r.discount and ns.Under(r.discount) or "cheap",
      r.daysToSell and (r.daysToSell < 1 and "should resell within a day" or "should resell in " .. ns.AboutDays(r.daysToSell))
      or "resale speed not known") end,
  sell = function(r)
    if r.undercut then return "somebody is cheaper than your auction" end
    if r.advice == "vendor" then return "a vendor pays more than you'd keep at the auction house" end
    if r.goodHour and r.gapPct >= 3 then return "this is one of its best hours" end
    return r.days and "in your bags, " .. Days(r.days) or "in your bags, sales speed not known"
  end,
  shop = function(r) return format("on your list, %d%% under its normal price", 100 - r.nowPct) end,
  craft = function(r) return format("costs %s%s%s to make", r.estimate and "~" or "", Money(r.cost), DIM) end,
  farm = function(r) return format("~%s sell every day", r.turn) end,
}

function ns.FillRow(row, r, now, stats, active)
  row.data = r
  if not r then row:Hide() return end
  row:Show()
  local name, icon, col = ns.ItemData(r.id)
  row.icon:SetTexture(icon)
  row.name:SetText(name)
  row.star.t:SetText(ForeverHoursDB.watch[r.id] and T.Color("warn", "*") or T.Color("faint", "*"))
  if col then
    row.name:SetTextColor(col.r, col.g, col.b)
    row.iconBorder:SetColorTexture(col.r * 0.8, col.g * 0.8, col.b * 0.8, 1)
  else
    K.TextColor(row.name, "text")
    K.Paint(row.iconBorder, "border")
  end
  row.line2:SetText(r.unknown and (DIM .. "no prices seen yet|r") or ns.PatternText(r, now))
  local s = stats[r.id]
  if s and r.lowH then row.strip:Paint(s, now) row.strip:Show() else row.strip:Hide() end
  local extra = s and ((ns.TrendText(s) ~= "" and ns.TrendText(s) .. "  " or "") .. ns.ConfLabel(s.conf)) or ""
  row.stripNote:SetText(extra)
  if ns.ahOpen then row.find:Enable() else row.find:Disable() end

  active = r.tab or active   -- the "Right now" screen shows rows of the other lists
  if active == "deals" then
    row.value:SetText(GOOD .. "+|r" .. Money(r.profit) .. DIM .. " profit|r")
    local qty = r.exact and r.qty or 1
    if r.vendor then
      row.valueSub:SetText(format("Buy %d at %s · a vendor pays %s", qty, Money(r.price), Money(r.vendorPrice)))
    else
      row.valueSub:SetText(format("Buy %d at %s (%s) · resell at %s", qty, Money(r.price),
        r.discount and ns.Under(r.discount) or "cheap", Money(r.post)))
    end
    local label = r.external and (ns.ExternalText(r.external, r.extAge, true) .. DIM .. " · sales speed unknown|r")
      or (s and ns.ConfLabel(s.conf) or "")
    if label == "" and s then label = ns.TrendText(s) end
    row.stripNote:SetText(format("%s %s%s%s", r.src == "full scan" and "scan" or "seen", ns.Ago(r.ts, now),
      r.daysToSell and (" · " .. Days(r.daysToSell)) or "", label ~= "" and (" · " .. label) or ""))
  elseif active == "shop" then
    if r.unknown then
      row.value:SetText(DIM .. "not seen yet|r")
      row.valueSub:SetText("Scan or browse the AH to learn its price")
    elseif r.cheapNow then
      row.value:SetText(GOOD .. "Buy now|r  " .. Money(r.nowPrice))
      row.valueSub:SetText(format("normally %s · now %d%% cheaper", Money(r.ref), 100 - r.nowPct))
    elseif r.whenH and r.when == 0 then
      row.value:SetText(GOOD .. "Cheap around now|r")
      row.valueSub:SetText(format("normally %s · usually %d%% cheaper this hour - check the AH", Money(r.ref), 100 - r.whenPct))
    elseif r.whenH then
      local h = HourText(r.whenH, now)
      row.value:SetText(format("%sWait until %s|r", WARN, h))
      row.valueSub:SetText(format("normally %s · usually %d%% cheaper at %s", Money(r.ref), 100 - r.whenPct, h))
    else
      row.value:SetText(r.nowPrice and Money(r.nowPrice) or Money(r.ref))
      row.valueSub:SetText((r.lowH and r.gapPct >= 3) and format("cheapest around %s", HourText(r.lowH, now)) or format("normally %s", Money(r.ref)))
    end
  elseif active == "sell" then
    if r.undercut then
      row.value:SetText(BAD .. "Undercut|r")
      row.valueSub:SetText(format("your %d at %s · cheapest now %s", r.count, Money(r.mine), Money(r.cheapest)))
      row.stripNote:SetText(DIM .. "cancel and repost if you like|r")
    elseif r.nodata then
      row.value:SetText(r.vendorEach > 0 and (Money(r.vendorEach * r.count) .. DIM .. " at a vendor|r") or (DIM .. "-|r"))
      row.valueSub:SetText(DIM .. format("%d in bags · not enough AH data yet", r.count) .. "|r")
      row.stripNote:SetText("")
    else
      row.value:SetText((r.estimate and "~" or "") .. Money(r.value) .. DIM .. format(" for %d|r", r.count))
      local adv
      if r.advice == "vendor" then adv = format("%sSell to a vendor|r (%s each)", WARN, Money(r.vendorEach))
      elseif r.advice == "nosale" then
        adv = format("%sHardly sells here|r - hold%s", WARN, r.vendorEach > 0 and (" or vendor (" .. Money(r.vendorEach) .. ")") or "")
      elseif r.advice == "saturated" and r.sellable >= 1 and r.sellable < r.count then
        adv = format("%sPost about %d|r at %s · the market won't take more yet", WARN, r.sellable, Money(r.post))
      elseif r.advice == "saturated" then adv = format("%sToo many listed|r - hold or vendor (%s)", WARN, Days(r.days))
      elseif r.advice == "hold" then adv = format("%sHold for now|r - normally %s", WARN, Money(r.ref))
      elseif r.advice == "wait" then adv = format("%sPost at %s|r for %s", WARN, HourText(r.adviceH, now), Money(r.post))
      else adv = format("%sPost now|r at %s", GOOD, Money(r.post)) end
      row.valueSub:SetText(adv)
      if r.external then
        row.stripNote:SetText(ns.ExternalText(r.external, r.extAge))
      elseif r.advice == "vendor" or r.advice == "hold" or r.advice == "saturated" or r.advice == "nosale" then
        row.stripNote:SetText("")
      else
        K.Fit(row.stripNote, DIM .. (r.postWhy or "") .. (r.days and (" · " .. Days(r.days)) or "") .. "|r", DIM .. (r.postWhy or "") .. "|r")
      end
    end
  elseif active == "craft" then
    local about = r.estimate and "~" or ""
    if r.profit then
      row.value:SetText(GOOD .. "+|r" .. about .. Money(r.profit) .. DIM .. " a craft|r")
      row.valueSub:SetText(format("costs %s%s · %s %s", about, Money(r.cost), r.vendor and "a vendor pays" or "sell at", Money(r.vendor and r.net or r.post)))
      row.stripNote:SetText(DIM .. (r.vendor and "sell it to a vendor" or r.perDay and format("~%s a day", Money(r.perDay)) or "sales speed not known") .. "|r")
    else
      row.value:SetText(DIM .. "can't tell yet|r")
      local full, short = ns.MissingText(r)
      K.Fit(row.valueSub, WARN .. full .. "|r", WARN .. short .. "|r")
      row.stripNote:SetText("")
    end
  elseif active == "farm" then
    row.value:SetText("~" .. Money(r.perDay) .. DIM .. " a day|r")
    local sell = r.highH and r.gapPct >= 3 and format(" · sell at %s", HourText(r.highH, now)) or ""
    row.valueSub:SetText(format("%s each · you could sell ~%s/day (market ~%s)%s", Money(r.each),
      r.share >= 10 and floor(r.share) or format("%.1f", r.share), r.turn, sell))
  elseif active == "flip" then
    row.value:SetText(GOOD .. "+|r" .. Money(r.net) .. DIM .. format(" each (%d%%)|r", r.netPct))
    row.valueSub:SetText(format("Buy at %s for %s · sell at %s for %s", HourText(r.lowH, now), Money(r.lowPrice),
      HourText(r.highH, now), Money(r.highPrice)))
  end
  if r.verb then row.line2:SetText(T.Color("accent", r.verb) .. DIM .. "  " .. WHY[r.tab](r) .. "|r") end
end
