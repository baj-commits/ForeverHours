-- ForeverHours: one row of a list, and what it says on each tab. Created by Baj.
local _, ns = ...

local format = string.format
local GOOD, BAD, WARN, DIM = ns.GOOD, ns.BAD, ns.WARN, ns.DIM
local Money, HourText, Days = ns.Money, ns.HourText, ns.Days
local K, T = ns.UI, ns.Theme
local ROW_H = 48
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
  if row.full[1] then K.TipLine(GameTooltip, " ") end
  for _, text in ipairs(row.full) do K.TipLine(GameTooltip, text) end   -- what was too long for the row
  K.TipLine(GameTooltip, DIM .. "Click: find it in the AH  ·  star: add to shopping list  ·  Shift-click: link|r")
  GameTooltip:Show()
end

-- The first text that fits. If that isn't the first one, the whole of it goes in the row's tooltip.
local function Fit(row, fs, full, ...)
  if K.Fit(fs, full, ...) > 1 then row.full[#row.full + 1] = full end
end

-- The left side ends 6 pixels before the right side begins.
local LEFT, LEFT_W, RIGHT_W = 56, 316, 270

function ns.CreateRow(parent, i)
  local row = CreateFrame("Button", nil, parent)
  row.isForeverHoursRow, row.full = true, {}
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
  row.name:SetPoint("TOPLEFT", row, "TOPLEFT", LEFT, -4)
  row.name:SetWidth(LEFT_W)
  row.name:SetWordWrap(false)
  row.line2 = K.Font(row, "small")
  row.line2:SetPoint("TOPLEFT", row, "TOPLEFT", LEFT, -21)
  row.line2:SetWidth(LEFT_W)
  row.line2:SetWordWrap(false)
  row.strip = K.HourBar(row)
  row.strip:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", LEFT, 4)
  row.stripNote = K.Font(row, "tiny", "muted")
  row.stripNote:SetPoint("LEFT", row.strip, "RIGHT", 6, 0)
  row.stripNote:SetWidth(LEFT_W - row.strip:GetWidth() - 6)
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
  row.valueSub:SetWidth(RIGHT_W)
  row.valueSub:SetWordWrap(false)
  row.value:SetWidth(RIGHT_W)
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

  row:SetScript("OnEnter", function(self) RowTooltip(self) if self.data and ns.LookAt then ns.LookAt(self.data) end end)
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
    if r.advice == "vendor" then return "a vendor pays more than you'd keep at the auction house", "a vendor pays more" end
    if r.goodHour and r.gapPct >= 3 then return "this is one of its best hours" end
    return r.days and "in your bags, " .. Days(r.days) or "in your bags, sales speed not known"
  end,
  shop = function(r) return format("on your list, %d%% under its normal price", 100 - r.nowPct) end,
  craft = function(r) return format("costs %s%s%s to make", r.estimate and "~" or "", Money(r.cost), DIM) end,
  farm = function(r) return format("~%s sell every day", ns.Count(r.turn)) end,
}

function ns.FillRow(row, r, now, stats, active)
  row.data = r
  if not r then row:Hide() return end
  for i = #row.full, 1, -1 do row.full[i] = nil end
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
  if r.verb then
    local why, short = WHY[r.tab](r)
    local verb = T.Color("accent", r.verb) .. DIM .. "  "
    Fit(row, row.line2, verb .. why .. "|r", verb .. (short or why) .. "|r")
  elseif r.unknown then row.line2:SetText(DIM .. "no prices seen yet|r")
  else Fit(row, row.line2, ns.PatternText(r, now)) end
  local s = stats[r.id]
  if s and r.lowH then row.strip:Paint(s, now) row.strip:Show() else row.strip:Hide() end
  local extra = s and ((ns.TrendText(s) ~= "" and ns.TrendText(s) .. "  " or "") .. ns.ConfLabel(s.conf)) or ""
  Fit(row, row.stripNote, extra, s and ns.ConfLabel(s.conf) or "")
  if ns.ahOpen then row.find:Enable() else row.find:Disable() end

  active = r.tab or active   -- the "Right now" screen shows rows of the other lists
  if active == "deals" then
    row.value:SetText(GOOD .. "+|r" .. Money(r.profit) .. DIM .. " profit|r")
    local qty = r.exact and r.qty or 1
    if r.vendor then
      local buy = format("Buy %d at %s", qty, Money(r.price))
      Fit(row, row.valueSub, format("%s · a vendor pays %s", buy, Money(r.vendorPrice)), buy)
    else
      local buy, resell = format("Buy %d at %s", qty, Money(r.price)), format(" · resell at %s", Money(r.post))
      Fit(row, row.valueSub, format("%s (%s)%s", buy, r.discount and ns.Under(r.discount) or "cheap", resell), buy .. resell, buy)
    end
    local label = r.external and (ns.ExternalText(r.external, r.extAge, true) .. DIM .. " · sales speed unknown|r")
      or (s and ns.ConfLabel(s.conf) or "")
    if label == "" and s then label = ns.TrendText(s) end
    local seen, days = ns.Ago(r.ts, now), r.daysToSell and Days(r.daysToSell)
    local full = format("%s %s%s%s", r.src == "full scan" and "scan" or "seen", seen,
      days and (" · " .. days) or "", label ~= "" and (" · " .. label) or "")
    if label ~= "" then Fit(row, row.stripNote, full, label, r.external
      and ns.ExternalText(r.external, r.extAge, true) or label)   -- how sure it is matters most
    else Fit(row, row.stripNote, full, seen .. (days and " · " .. days or ""), days or seen) end
  elseif active == "shop" then
    if r.unknown then
      row.value:SetText(DIM .. "not seen yet|r")
      row.valueSub:SetText("Scan or browse the AH to learn its price")
    elseif r.cheapNow then
      row.value:SetText(GOOD .. "Buy now|r  " .. Money(r.nowPrice))
      row.valueSub:SetText(format("normally %s · now %d%% cheaper", Money(r.ref), 100 - r.nowPct))
    elseif r.whenH and r.when == 0 then
      row.value:SetText(GOOD .. "Cheap around now|r")
      local usual = format("usually %d%% cheaper this hour", 100 - r.whenPct)
      Fit(row, row.valueSub, format("normally %s · %s - check the AH", Money(r.ref), usual), format("normally %s · %s", Money(r.ref), usual), usual)
    elseif r.whenH then
      local h = HourText(r.whenH, now)
      row.value:SetText(format("%sWait until %s|r", WARN, h))
      local usual = format("usually %d%% cheaper at %s", 100 - r.whenPct, h)
      Fit(row, row.valueSub, format("normally %s · %s", Money(r.ref), usual), usual)
    else
      row.value:SetText(r.nowPrice and Money(r.nowPrice) or Money(r.ref))
      row.valueSub:SetText((r.lowH and r.gapPct >= 3) and format("cheapest around %s", HourText(r.lowH, now)) or format("normally %s", Money(r.ref)))
    end
  elseif active == "sell" then
    if r.undercut then
      row.value:SetText(BAD .. "Undercut|r")
      Fit(row, row.valueSub, format("your %d at %s · cheapest now %s", r.count, Money(r.mine), Money(r.cheapest)),
        format("yours %s · cheapest %s", Money(r.mine), Money(r.cheapest)), format("cheapest now %s", Money(r.cheapest)))
      row.stripNote:SetText(DIM .. "see the Cancelling tab|r")
    elseif r.nodata then
      row.value:SetText(r.vendorEach > 0 and (Money(r.vendorEach * r.count) .. DIM .. " at a vendor|r") or (DIM .. "-|r"))
      row.valueSub:SetText(DIM .. format("%d in bags · not enough AH data yet", r.count) .. "|r")
      row.stripNote:SetText("")
    else
      row.value:SetText((r.estimate and "~" or "") .. Money(r.value) .. DIM .. format(" for %d|r", r.count))
      local adv, short
      if r.advice == "vendor" then adv = format("%sSell to a vendor|r (%s each)", WARN, Money(r.vendorEach))
      elseif r.advice == "nosale" then
        adv = format("%sHardly sells here|r - hold%s", WARN, r.vendorEach > 0 and (" or vendor (" .. Money(r.vendorEach) .. ")") or "")
        short = WARN .. "Hardly sells here|r - hold"
      elseif r.advice == "saturated" and r.sellable >= 1 and r.sellable < r.count then
        adv = format("%sPost about %d|r at %s · the market won't take more yet", WARN, r.sellable, Money(r.post))
        short = format("%sPost about %d|r at %s", WARN, r.sellable, Money(r.post))
      elseif r.advice == "saturated" then adv = format("%sToo many listed|r - hold or vendor (%s)", WARN, Days(r.days))
      elseif r.advice == "hold" then adv = format("%sHold for now|r - normally %s", WARN, Money(r.ref))
      elseif r.advice == "wait" then adv = format("%sPost at %s|r for %s", WARN, HourText(r.adviceH, now), Money(r.post))
      else adv = format("%sPost now|r at %s", GOOD, Money(r.post)) end
      Fit(row, row.valueSub, adv, short or adv)
      if r.external then
        row.stripNote:SetText(ns.ExternalText(r.external, r.extAge))
      elseif r.advice == "vendor" or r.advice == "hold" or r.advice == "saturated" or r.advice == "nosale" then
        row.stripNote:SetText("")
      else
        Fit(row, row.stripNote, DIM .. (r.postWhy or "") .. (r.days and (" · " .. Days(r.days)) or "") .. "|r", DIM .. (r.postWhy or "") .. "|r")
      end
    end
  elseif active == "craft" then
    local about = r.estimate and "~" or ""
    if r.profit then
      row.value:SetText(GOOD .. "+|r" .. about .. Money(r.profit) .. DIM .. " a craft|r")
      local cost = format("costs %s%s", about, Money(r.cost))
      Fit(row, row.valueSub, format("%s · %s %s", cost, r.vendor and "a vendor pays" or "sell at", Money(r.vendor and r.net or r.post)), cost)
      row.stripNote:SetText(DIM .. (r.vendor and "sell it to a vendor" or r.perDay and format("~%s a day", Money(r.perDay)) or "sales speed not known") .. "|r")
    else
      row.value:SetText(DIM .. "can't tell yet|r")
      local full, short = ns.MissingText(r)
      Fit(row, row.valueSub, WARN .. full .. "|r", WARN .. short .. "|r")
      row.stripNote:SetText("")
    end
  elseif active == "farm" then
    row.value:SetText("~" .. Money(r.perDay) .. DIM .. " a day|r")
    local each, share = Money(r.each) .. " each", ns.Count(r.share)
    local best = r.highH and r.gapPct >= 3 and format(" · best at %s", HourText(r.highH, now)) or ""
    Fit(row, row.valueSub, format("%s · you could sell ~%s of the ~%s a day%s", each, share, ns.Count(r.turn), best),
      format("%s · sell ~%s a day%s", each, share, best), format("%s · sell ~%s a day", each, share), each)
  elseif active == "flip" then
    row.value:SetText(GOOD .. "+|r" .. Money(r.net) .. DIM .. format(" each (%d%%)|r", r.netPct))
    local buy, sell = HourText(r.lowH, now), HourText(r.highH, now)
    Fit(row, row.valueSub, format("Buy at %s for %s · sell at %s for %s", buy, Money(r.lowPrice), sell, Money(r.highPrice)),
      format("Buy at %s · sell at %s", buy, sell))
  end
end
