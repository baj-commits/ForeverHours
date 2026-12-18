-- ForeverHours: window, tooltip lines and slash commands. Created by Baj.
local ADDON, ns = ...

local floor, format = math.floor, string.format
local W, H = 740, 560
local ROW_H, ROWS = 50, 7
ns.ICON = "Interface\\AddOns\\ForeverHours\\Media\\ForeverHours"
ns.ICON_ROUND = "Interface\\AddOns\\ForeverHours\\Media\\ForeverHoursRound"
ns.LOGO = "Interface\\AddOns\\ForeverHours\\Media\\ForeverHoursLogo"
local ACCENT = { 0.31, 0.76, 0.97 }
local GOOD, BAD, WARN, DIM = "|cff5fd38d", "|cffff7a6b", "|cffffc857", "|cff8a93a3"

-------------------------------------------------------------------- formatting
-- 12g 34s 5c, coloured, readable at small sizes. Drops copper above 10g and silver above 1000g.
function ns.Money(c)
  c = floor((c or 0) + 0.5)
  local g, s, cp = floor(c / 10000), floor(c / 100) % 100, c % 100
  local parts = {}
  if g > 0 then
    local gs = tostring(g):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    parts[#parts + 1] = "|cffffd24a" .. gs .. "g|r"
  end
  if s > 0 and g < 1000 then parts[#parts + 1] = "|cffd0d4dc" .. s .. "s|r" end
  if (cp > 0 and g < 10) or #parts == 0 then parts[#parts + 1] = "|cffe0975a" .. cp .. "c|r" end
  return table.concat(parts, " ")
end
local Money = ns.Money

local function Pct(p)  -- 88 -> "-12%", 109 -> "+9%"
  local d = p - 100
  if d == 0 then return "±0%" end
  return (d > 0 and "+" or "") .. d .. "%"
end

local function HourText(h, now) return (ns.HourLabel(h, now)) end

local function ItemData(key)
  local id = ns.ItemIDOf(key)
  local name, _, quality
  if C_Item and C_Item.GetItemInfo then name, _, quality = C_Item.GetItemInfo(id) end
  local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)
  if not quality and C_Item and C_Item.GetItemQualityByID then quality = C_Item.GetItemQualityByID(id) end
  if not name and C_Item and C_Item.RequestLoadItemDataByID then
    C_Item.RequestLoadItemDataByID(id)
    ns.waitingItems = true
  end
  local col = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
  if name then name = ns.ItemName(key) or name end
  return name or ("Item " .. id), icon or 134400, col
end

-------------------------------------------------------------------- frame
local frame, rows, tabs, list, offset = nil, {}, {}, {}, 0
local active = "deals"

local function Tex(parent, layer, r, g, b, a)
  local t = parent:CreateTexture(nil, layer)
  t:SetColorTexture(r, g, b, a or 1)
  return t
end

local function Font(parent, size, flags, layer)
  local fs = parent:CreateFontString(nil, layer or "OVERLAY")
  fs:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size, flags or "")
  fs:SetShadowOffset(1, -1)
  fs:SetShadowColor(0, 0, 0, 0.8)
  fs:SetJustifyH("LEFT")
  return fs
end

-- 24 small cells, left = the current hour, right = 23 hours later. Green = cheap, red = dear.
local function MakeHourStrip(parent)
  local strip = CreateFrame("Frame", nil, parent)
  strip:SetSize(24 * 7, 8)
  strip.cells = {}
  for i = 0, 23 do
    local c = Tex(strip, "ARTWORK", 0.2, 0.22, 0.26, 1)
    c:SetSize(6, i == 0 and 10 or 6)   -- the taller first cell is "now"
    c:SetPoint("LEFT", i * 7, 0)
    strip.cells[i] = c
  end
  return strip
end

local function PaintStrip(strip, s, now)
  local cur = ns.CurrentUTCHour(now)
  for i = 0, 23 do
    local p = s.hours[(cur + i) % 24]
    local c = strip.cells[i]
    if p then
      local d = math.max(-20, math.min(20, p - 100)) / 20  -- -1 cheap .. +1 dear
      -- colour-blind-safe: blue = cheap, orange = dear
      if d < 0 then c:SetColorTexture(0.35 + 0.25 * d, 0.55 - 0.05 * d, 0.70 - 0.25 * d, 1)
      else c:SetColorTexture(0.55 + 0.4 * d, 0.50 + 0.05 * d, 0.40 - 0.25 * d, 1) end
    else
      c:SetColorTexture(0.2, 0.22, 0.26, 1)
    end
  end
end

local function RowTooltip(row)
  local r = row.data
  if not r then return end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  if GameTooltip.SetItemByID then GameTooltip:SetItemByID(ns.ItemIDOf(r.id)) end
  ns.AddHourLines(GameTooltip, r.id, true)
  GameTooltip:AddLine("|cff8a93a3Click: search the AH  ·  star: watch  ·  Shift-click: link|r")
  GameTooltip:Show()
end

local function CreateRow(parent, i)
  local row = CreateFrame("Button", nil, parent)
  row.isForeverHoursRow = true
  row:SetHeight(ROW_H)
  row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
  row:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
  row.bg = Tex(row, "BACKGROUND", 1, 1, 1, i % 2 == 0 and 0.025 or 0)
  row.bg:SetAllPoints()
  row.hl = Tex(row, "HIGHLIGHT", ACCENT[1], ACCENT[2], ACCENT[3], 0.08)
  row.hl:SetAllPoints()

  row.iconBorder = Tex(row, "ARTWORK", 0.3, 0.3, 0.3, 1)
  row.iconBorder:SetSize(36, 36)
  row.iconBorder:SetPoint("LEFT", 10, 0)
  row.icon = row:CreateTexture(nil, "OVERLAY")
  row.icon:SetSize(34, 34)
  row.icon:SetPoint("CENTER", row.iconBorder)
  row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

  row.name = Font(row, 13)
  row.name:SetPoint("TOPLEFT", row.iconBorder, "TOPRIGHT", 10, -1)
  row.name:SetWidth(330)
  row.name:SetWordWrap(false)
  row.line2 = Font(row, 11)
  row.line2:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -4)
  row.line2:SetWidth(330)
  row.line2:SetWordWrap(false)
  row.strip = MakeHourStrip(row)
  row.strip:SetPoint("BOTTOMLEFT", row.iconBorder, "BOTTOMRIGHT", 10, -1)
  row.stripNote = Font(row, 9)
  row.stripNote:SetPoint("LEFT", row.strip, "RIGHT", 6, 0)
  row.stripNote:SetTextColor(0.55, 0.58, 0.64)

  row.value = Font(row, 14)
  row.value:SetJustifyH("RIGHT")
  row.value:SetPoint("TOPRIGHT", -14, -8)
  row.valueSub = Font(row, 10)
  row.valueSub:SetJustifyH("RIGHT")
  row.valueSub:SetPoint("TOPRIGHT", row.value, "BOTTOMRIGHT", 0, -4)
  row.valueSub:SetTextColor(0.6, 0.63, 0.7)

  row.find = CreateFrame("Button", nil, row)
  row.find:SetSize(44, 18)
  row.find:SetPoint("BOTTOMRIGHT", -14, 6)
  row.find.bg = Tex(row.find, "BACKGROUND", ACCENT[1], ACCENT[2], ACCENT[3], 0.25)
  row.find.bg:SetAllPoints()
  row.find.hl = Tex(row.find, "HIGHLIGHT", 1, 1, 1, 0.12)
  row.find.hl:SetAllPoints()
  row.find.t = Font(row.find, 10)
  row.find.t:SetPoint("CENTER")
  row.find.t:SetText("Find")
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
  row.star.t = Font(row.star, 14)
  row.star.t:SetPoint("CENTER")
  row.star:SetScript("OnClick", function() if row.data then ns.ToggleWatch(row.data.id) ns.Refresh() end end)
  row.star:SetScript("OnEnter", function(b)
    GameTooltip:SetOwner(b, "ANCHOR_LEFT")
    GameTooltip:SetText("Watch: the sniper searches watched items first")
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
      ns.Print((on and "watching " or "stopped watching ") .. (ns.ItemName(r.id) or ("item " .. r.id)) .. " (the sniper searches watched items first).")
      ns.Refresh()
    elseif IsModifiedClick and IsModifiedClick("CHATLINK") then
      local _, link = C_Item.GetItemInfo(ns.ItemIDOf(r.id))
      if link then ChatEdit_InsertLink(link) end
    else
      ns.SearchAH(r.id)
    end
  end)
  return row
end

local max, min = math.max, math.min

-- "Cheapest 03:00 80s · Dearest 21:00 1g 25s · gap 56%"
local function PatternText(r, now)
  if not r.lowH then return DIM .. "best buy/sell hours: not enough days of history yet|r" end
  if r.gapPct < 3 then return DIM .. format("steady price across the day (%d/24 hours known)", r.n) .. "|r" end
  return format("%sCheapest %s|r %s  %s·|r  %sDearest %s|r %s  %s·|r  gap %s%d%%|r",
    GOOD, HourText(r.lowH, now), Money(r.lowPrice), DIM, BAD, HourText(r.highH, now), Money(r.highPrice), DIM,
    WARN, r.gapPct)
end

local function Ago(ts, now)
  local m = floor((now - ts) / 60)
  if m < 60 then return m .. " min ago" end
  return floor(m / 60) .. " h ago"
end

local function FillRow(row, r, now, stats)
  row.data = r
  if not r then row:Hide() return end
  row:Show()
  local name, icon, col = ItemData(r.id)
  row.icon:SetTexture(icon)
  row.name:SetText(name)
  row.star.t:SetText(ForeverHoursDB.watch[r.id] and "|cffffc857*|r" or "|cff4a505c*|r")
  if col then
    row.name:SetTextColor(col.r, col.g, col.b)
    row.iconBorder:SetColorTexture(col.r * 0.8, col.g * 0.8, col.b * 0.8, 1)
  else
    row.name:SetTextColor(1, 1, 1)
    row.iconBorder:SetColorTexture(0.3, 0.3, 0.3, 1)
  end
  row.line2:SetText(PatternText(r, now))
  local s = stats[r.id]
  if s then
    PaintStrip(row.strip, s, now)
    row.strip:Show()
  else
    row.strip:Hide()
  end
  row.stripNote:SetText(s and format("next 24 h · %s", ns.ConfLabel(s.conf)) or "")
  row.find:SetShown(true)
  if ns.ahOpen then row.find:Enable() row.find.t:SetTextColor(1, 1, 1) else row.find:Disable() row.find.t:SetTextColor(0.45, 0.47, 0.5) end

  if active == "deals" then
    row.value:SetText(GOOD .. "+|r" .. Money(r.profit) .. DIM .. " profit|r")
    local qty = r.exact and (r.qty .. "x") or "1x"
    if r.vendor then
      row.valueSub:SetText(format("%s at %s  >  %svendor|r %s", qty, Money(r.price), GOOD, Money(r.vendorPrice)))
    else
      local days = r.daysToSell and r.daysToSell > 3 and format("  %s~%.0fd|r", WARN, r.daysToSell) or ""
      row.valueSub:SetText(format("%s at %s (%s)  >  net %s%s", qty, Money(r.price),
        r.discount and Pct(100 - r.discount) or "?", Money(r.resale), days))
    end
    row.stripNote:SetText(format("%s, %s · %s", r.src, Ago(r.ts, now), ns.ConfLabel(r.conf)))
  elseif active == "buy" then
    if r.cheapNow then
      row.value:SetText(GOOD .. "Buy now|r  " .. Money(r.nowPrice))
      row.valueSub:SetText(format("usually %s lowest (%s)", Money(r.base), Pct(r.nowPct)))
    else
      local h = HourText(r.whenH, now)
      row.value:SetText((r.when == 0 and (GOOD .. "This hour|r  ") or format("%sat %s|r  ", GOOD, h))
        .. Money(floor(r.base * r.whenPct / 100 + 0.5)))
      row.valueSub:SetText(format("usually %s · typically %s at %s", Money(r.base), Pct(r.whenPct), h))
    end
  elseif active == "sell" then
    row.value:SetText(Money(r.value) .. DIM .. format(" for %d|r", r.count))
    local adv
    if r.advice == "vendor" then adv = format("%sVendor|r %s each", WARN, Money(r.vendorEach))
    elseif r.advice == "now" then adv = GOOD .. "Post now|r at " .. Money(r.post)
    elseif r.advice == "wait" then adv = format("%sPost at %s|r (%s), %s", WARN, HourText(r.adviceH, now), Pct(r.highPct), Money(r.post))
    else adv = "Post at " .. Money(r.post) end
    row.valueSub:SetText(adv)
    row.stripNote:SetText(DIM .. (r.postWhy or "") .. "|r")
  elseif active == "farm" then
    row.value:SetText("~" .. Money(r.perDay) .. DIM .. " /day|r")
    local sell = r.highH and format(" · sell %s", HourText(r.highH, now)) or ""
    row.valueSub:SetText(format("%s each · ~%s/day leave%s", Money(r.usual), r.turn, sell))
  elseif active == "flip" then
    row.value:SetText(GOOD .. "+|r" .. Money(r.net) .. DIM .. format(" /unit (%d%%)|r", r.netPct))
    row.valueSub:SetText(format("buy %s %s  >  sell %s %s", HourText(r.lowH, now), Money(r.lowPrice),
      HourText(r.highH, now), Money(r.highPrice)))
  end
end

-------------------------------------------------------------------- getting started
local function Check(done, text) return (done and (GOOD .. "[x]|r ") or (DIM .. "[  ]|r ")) .. text end

function ns.GettingStarted(sum, now)
  local hoursOk = sum.hours >= ns.MIN_OBS_FOR_USUAL
  local patOk = sum.readyHours >= ns.MIN_HOURS_FOR_PATTERN
  local steps = {
    Check(sum.hours > 0, "Open the auction house and press |cff4fc3f7Scan|r (or browse - everything you see is recorded)"),
    Check(hoursOk, format("Usual prices: seen at %d different clock hours  (%d/%d)", ns.MIN_OBS_FOR_USUAL, min(sum.hours, ns.MIN_OBS_FOR_USUAL), ns.MIN_OBS_FOR_USUAL)),
    Check(sum.turnReady, "Sales speed (Farm): two full scans less than 2 h apart - Scan, wait 15 min, Scan again"),
    Check(patOk, format("Best buy/sell hours: %d hours of the day, each on %d different days  (%d/%d)",
      ns.MIN_HOURS_FOR_PATTERN, ns.MIN_DAYS_PER_HOUR, min(sum.readyHours, ns.MIN_HOURS_FOR_PATTERN), ns.MIN_HOURS_FOR_PATTERN)),
  }
  local done = (sum.hours > 0 and 1 or 0) + (hoursOk and 1 or 0) + (sum.turnReady and 1 or 0) + (patOk and 1 or 0)
  local fill = ns.HoursToFill(sum.hourCounts or {}, now, 5)
  local L = { format("|cffffffffGetting started  %d/4|r", done), " " }
  for _, l in ipairs(steps) do L[#L + 1] = l end
  if #fill > 0 then
    L[#L + 1] = " "
    L[#L + 1] = DIM .. "Most useful times to scan next (your time):|r " .. table.concat(fill, ", ")
  end
  return table.concat(L, "\n"), done
end

-------------------------------------------------------------------- content
local listCache = {}
local statusLogo
local notesText, headerSub, statusText, emptyText, scanBtn, snipeBtn, scrollThumb

local INTRO = {
  deals = "Listings you can buy now and resell at the usual price with %d%%+ profit after the %d%% AH cut, or sell to a vendor "
    .. "for more than they cost. Click a row to search it; you buy with your own click. Alt-click = watch.",
  buy = "Cheap at least %d%% under usual, right now or typically in the next %d h (until %s).",
  sell = "Your bags: what each item is worth and the best hour to post it. Total %s.",
  farm = "Ranked by usual price x units leaving the AH per day. Sell at the dearest hour.",
  flip = "Typically cheap at one hour and dear at another; profit after the %d%% AH cut, at least %d%% gap.",
  status = "Your price history, settings and commands.",
}

local function StatusBody(stats, sum, ctx)
  local now = ctx.now
  local L = {}
  local function add(k, v) L[#L + 1] = format("%s%-24s|r %s", DIM, k, v) end
  add("Auction house", ns.HouseName())
  local n = 0
  for _ in pairs(stats) do n = n + 1 end
  add("Items with history", tostring(n))
  if sum.hours > 0 then
    add("History", format("%d clock hours over %d days (%s to %s)", sum.hours, sum.days, date("%d %b %H:%M", sum.first), date("%d %b %H:%M", sum.last)))
  end
  add("Hours of the day ready", format("%d / 24  (each needs %d different days)", sum.readyHours, ns.MIN_DAYS_PER_HOUR))
  add("Full scans (14 days)", tostring(sum.fullScans))
  local cd = ns.ScanCooldown()
  add("Next full scan", cd > 0 and format("in %d:%02d", floor(cd / 60), cd % 60) or "available")
  add("Your time now", date("%a %H:%M", now))
  L[#L + 1] = " "
  add("Buy window", format("now + %d h   /fh hours N", ctx.lookahead))
  add("Cheap means", format("%d%% under usual   /fh pct N", ctx.buyPct))
  add("Deals need", format("%d%% profit after cut   /fh deal N", ctx.dealPct))
  add("Flips need", format("%d%% gap, %d%% AH cut   /fh flip N, /fh cut N|auto", ctx.flipPct, ctx.cutPct))
  add("Ignore items under", Money(ctx.minPrice) .. "   /fh min 10s")
  add("Sniper sound", (ns.Setting("sound") and "on" or "off") .. "   /fh sound")
  L[#L + 1] = " "
  L[#L + 1] = (ns.GettingStarted(sum, now))
  L[#L + 1] = " "
  L[#L + 1] = DIM .. "Tips: scan at different times of day for a few days to unlock best hours. Two full scans under 2 h apart"
  L[#L + 1] = DIM .. "measure sales speed. Prices are what your scans saw, not promises. Hours are in your local time."
  return table.concat(L, "\n")
end

function ns.Refresh()
  if not frame or not frame:IsShown() then return end
  ns.waitingItems = false
  local stats = ns.GetStats()
  local ctx = ns.Context()
  local sum = ns.Store():Summary(ctx.now)
  local notes, level = ns.HistoryNotes(sum, ctx)
  local now = ctx.now
  headerSub:SetText(format("%s  ·  %s your time", ns.HouseName(), date("%a %H:%M", now)))

  -- lists are rebuilt only when data, tab or settings change, or every 5 minutes
  local items, total
  local key = active .. ":" .. ns.version .. ":" .. floor(now / 300)
  if listCache.key == key then
    items, total = listCache.items, listCache.total
  else
    if active == "deals" then items = ns.DealList()
    elseif active == "buy" then items = ns.BuildBuy(stats, ctx)
    elseif active == "sell" then items, total = ns.BuildSell(ns.BagItems(), stats, ctx)
    elseif active == "farm" then items = ns.BuildFarm(stats, ctx)
    elseif active == "flip" then items = ns.BuildFlip(stats, ctx) end
    listCache = { key = key, items = items, total = total }
  end

  local intro = INTRO[active]
  if active == "deals" then intro = format(intro, ctx.dealPct, ctx.cutPct)
  elseif active == "buy" then intro = format(intro, ctx.buyPct, ctx.lookahead, HourText((ns.CurrentUTCHour(now) + ctx.lookahead + 1) % 24, now))
  elseif active == "sell" then intro = format(intro, Money(total or 0))
  elseif active == "flip" then intro = format(intro, ctx.cutPct, ctx.flipPct) end
  local lines = { intro }
  if ns.crunching then lines[#lines + 1] = DIM .. "updating prices...|r" end
  if active ~= "deals" then for _, n in ipairs(notes) do lines[#lines + 1] = WARN .. n .. "|r" end end
  notesText:SetText(table.concat(lines, "\n"))

  for k, t in pairs(tabs) do t:SetActive(k == active) end

  if active == "status" then
    list = {}
    statusText:SetText(StatusBody(stats, sum, ctx))
    statusText:Show()
    statusLogo:Show()
  else
    statusText:Hide()
    statusLogo:Hide()
    list = items or {}
  end
  local maxOff = max(0, #list - ROWS)
  if offset > maxOff then offset = maxOff end
  for i = 1, ROWS do FillRow(rows[i], list[offset + i], now, stats) end

  if active ~= "status" and #list == 0 then
    local why
    if active == "deals" then
      why = ns.ahOpen and "No deals in the last 30 min. Press Scan (full scan) or Sniper, or browse categories."
        or "Open the auction house, then press Scan or Sniper."
    elseif level == "none" or level == "thin" or (level == "nohours" and (active == "buy" or active == "flip")) then
      why = (ns.GettingStarted(sum, now))
    elseif active == "sell" then why = "Nothing in your bags that has price history yet."
    elseif active == "farm" and not ctx.hasTurnover then
      why = "Farm needs sales speed: make two full scans less than 2 hours apart (Scan, wait 15 min, Scan again)."
    elseif level == "thin" or level == "nohours" and (active == "flip") then why = "Not enough history for this list yet (see above)."
    else why = "Nothing matches right now. Try /fh pct 5 or /fh hours 6 for a wider net." end
    emptyText:SetText(why)
    emptyText:SetJustifyH(why:find("Getting started") and "LEFT" or "CENTER")
    emptyText:Show()
  else
    emptyText:Hide()
  end

  if maxOff > 0 then
    local track = ROWS * ROW_H
    local th = max(24, track * ROWS / #list)
    scrollThumb:SetHeight(th)
    scrollThumb:ClearAllPoints()
    scrollThumb:SetPoint("TOP", scrollThumb:GetParent(), "TOP", 0, -((track - th) * offset / maxOff))
    scrollThumb:Show()
  else
    scrollThumb:Hide()
  end
  frame.count:SetText(active ~= "status" and #list > 0 and format("%d items", #list) or "")

  local st = ns.scan.state
  if st == "reading" or st == "saving" then
    scanBtn:SetText(format("%s %d%%", ns.scan.label, ns.scan.total > 0 and floor(100 * ns.scan.done / ns.scan.total) or 0))
    scanBtn:Disable()
  elseif st == "waiting" then scanBtn:SetText("Scanning...") scanBtn:Disable()
  elseif not ns.ahOpen then scanBtn:SetText("Scan") scanBtn:Disable()
  else
    local cd = ns.ScanCooldown()
    if cd > 0 then scanBtn:SetText(format("Scan in %d:%02d", floor(cd / 60), cd % 60)) scanBtn:Disable()
    else
      scanBtn:SetText("Scan  (ready)")
      scanBtn:Enable()
    end
  end
  if ns.ahOpen and st == "idle" and ns.ScanCooldown() == 0 then
    scanBtn.bg:SetColorTexture(0.37, 0.83, 0.55, 0.25 + 0.15 * math.abs(math.sin(GetTime and GetTime() * 3 or 0)))
  else
    scanBtn.bg:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.18)
  end
  if ns.sniper.active then
    snipeBtn:SetText("Stop sniper")
    snipeBtn.bg:SetColorTexture(0.9, 0.35, 0.3, 0.35)
  else
    snipeBtn:SetText("Sniper")
    snipeBtn.bg:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.18)
  end
  if ns.ahOpen then snipeBtn:Enable() else snipeBtn:Disable() end
  frame.snipeInfo:SetText(ns.sniper.active and (DIM .. (ns.sniper.status or ("searching: " .. (ns.sniper.current or "..."))) .. "|r") or "")
end

local pending
function ns.RefreshSoon()
  if pending or not frame or not frame:IsShown() then return end
  pending = true
  C_Timer.After(0.4, function() pending = false ns.Refresh() end)
end

local function MakeTab(parent, key, label, x)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(108, 28)
  b:SetPoint("TOPLEFT", x, -44)
  b.text = Font(b, 13)
  b.text:SetPoint("CENTER")
  b.text:SetJustifyH("CENTER")
  b.text:SetText(label)
  b.line = Tex(b, "ARTWORK", ACCENT[1], ACCENT[2], ACCENT[3], 1)
  b.line:SetHeight(2)
  b.line:SetPoint("BOTTOMLEFT", 8, 0)
  b.line:SetPoint("BOTTOMRIGHT", -8, 0)
  b.hl = Tex(b, "HIGHLIGHT", 1, 1, 1, 0.05)
  b.hl:SetAllPoints()
  function b:SetActive(on)
    self.line:SetShown(on)
    if on then self.text:SetTextColor(1, 1, 1) else self.text:SetTextColor(0.6, 0.64, 0.7) end
  end
  b:SetScript("OnClick", function() active = key offset = 0 ns.Refresh() end)
  tabs[key] = b
end

local function FlatButton(parent, w, label)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, 24)
  b.bg = Tex(b, "BACKGROUND", ACCENT[1], ACCENT[2], ACCENT[3], 0.18)
  b.bg:SetAllPoints()
  b.hl = Tex(b, "HIGHLIGHT", ACCENT[1], ACCENT[2], ACCENT[3], 0.18)
  b.hl:SetAllPoints()
  b.label = Font(b, 12)
  b.label:SetPoint("CENTER")
  b.label:SetJustifyH("CENTER")
  function b:SetText(t) self.label:SetText(t) end
  b:SetScript("OnDisable", function(self) self.label:SetTextColor(0.5, 0.52, 0.56) self.bg:SetAlpha(0.4) end)
  b:SetScript("OnEnable", function(self) self.label:SetTextColor(1, 1, 1) self.bg:SetAlpha(1) end)
  b:SetText(label)
  return b
end


local function Build()
  frame = CreateFrame("Frame", "ForeverHoursFrame", UIParent)
  frame:SetSize(W, H)
  frame:SetFrameStrata("HIGH")
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  tinsert(UISpecialFrames, "ForeverHoursFrame")   -- Escape closes it

  local border = Tex(frame, "BACKGROUND", 0.24, 0.27, 0.32, 1) border:SetAllPoints()
  local bg = Tex(frame, "BACKGROUND", 0.055, 0.063, 0.08, 0.97)
  bg:SetPoint("TOPLEFT", 1, -1) bg:SetPoint("BOTTOMRIGHT", -1, 1)
  local head = Tex(frame, "BORDER", 0.085, 0.1, 0.13, 1)
  head:SetPoint("TOPLEFT", 1, -1) head:SetPoint("TOPRIGHT", -1, -1) head:SetHeight(72)
  local accent = Tex(frame, "ARTWORK", ACCENT[1], ACCENT[2], ACCENT[3], 1)
  accent:SetPoint("TOPLEFT", 1, -1) accent:SetPoint("TOPRIGHT", -1, -1) accent:SetHeight(2)

  local logo = frame:CreateTexture(nil, "ARTWORK")
  logo:SetSize(28, 28)
  logo:SetPoint("TOPLEFT", 12, -8)
  logo:SetTexture(ns.ICON)
  local title = Font(frame, 17)
  title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
  title:SetText("|cff4fc3f7Forever|rHours")
  local by = Font(frame, 10)
  by:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 1)
  by:SetText("Created by Baj")
  by:SetTextColor(0.55, 0.58, 0.64)
  headerSub = Font(frame, 11)
  headerSub:SetPoint("TOPRIGHT", -40, -16)
  headerSub:SetJustifyH("RIGHT")
  headerSub:SetTextColor(0.6, 0.64, 0.7)

  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)

  local x = 12
  for _, t in ipairs({ { "deals", "Deals" }, { "buy", "Buy" }, { "sell", "Sell" }, { "farm", "Farm" },
                       { "flip", "Flip" }, { "status", "Status" } }) do
    MakeTab(frame, t[1], t[2], x)
    tabs[t[1]]:SetWidth(84)
    x = x + 88
  end

  frame.count = Font(frame, 11)
  frame.count:SetPoint("TOPRIGHT", -16, -52)
  frame.count:SetJustifyH("RIGHT")
  frame.count:SetTextColor(0.55, 0.58, 0.64)

  notesText = Font(frame, 11)
  notesText:SetPoint("TOPLEFT", 16, -82)
  notesText:SetPoint("TOPRIGHT", -16, -82)
  notesText:SetSpacing(3)
  notesText:SetHeight(44)
  if notesText.SetMaxLines then notesText:SetMaxLines(3) end
  notesText:SetJustifyV("TOP")
  notesText:SetTextColor(0.78, 0.81, 0.86)

  local body = CreateFrame("Frame", nil, frame)
  body:SetPoint("TOPLEFT", 8, -132)
  body:SetPoint("TOPRIGHT", -16, -132)
  body:SetHeight(ROWS * ROW_H)
  body:EnableMouseWheel(true)
  body:SetScript("OnMouseWheel", function(_, delta)
    offset = max(0, min(max(0, #list - ROWS), offset - delta * 2))
    ns.Refresh()
  end)
  for i = 1, ROWS do rows[i] = CreateRow(body, i) end

  local track = Tex(frame, "ARTWORK", 1, 1, 1, 0.04)
  track:SetPoint("TOPLEFT", body, "TOPRIGHT", 4, 0)
  track:SetSize(4, ROWS * ROW_H)
  local trackFrame = CreateFrame("Frame", nil, frame)
  trackFrame:SetAllPoints(track)
  scrollThumb = Tex(trackFrame, "OVERLAY", ACCENT[1], ACCENT[2], ACCENT[3], 0.6)
  scrollThumb:SetWidth(4)

  statusLogo = body:CreateTexture(nil, "ARTWORK")
  statusLogo:SetSize(128, 128)
  statusLogo:SetPoint("TOPRIGHT", -12, -4)
  statusLogo:SetTexture(ns.LOGO)
  statusLogo:Hide()
  statusText = Font(body, 12)
  statusText:SetPoint("TOPLEFT", 10, -4)
  statusText:SetPoint("TOPRIGHT", -150, -4)
  statusText:SetSpacing(4)
  statusText:SetTextColor(0.9, 0.92, 0.95)
  statusText:Hide()

  emptyText = Font(body, 13)
  emptyText:SetPoint("TOPLEFT", 40, -40)
  emptyText:SetPoint("TOPRIGHT", -40, -40)
  emptyText:SetSpacing(5)
  emptyText:SetJustifyH("CENTER")
  emptyText:SetTextColor(0.65, 0.68, 0.74)

  local foot = Tex(frame, "BORDER", 0.085, 0.1, 0.13, 1)
  foot:SetPoint("BOTTOMLEFT", 1, 1) foot:SetPoint("BOTTOMRIGHT", -1, 1) foot:SetHeight(40)
  scanBtn = FlatButton(frame, 120, "Scan")
  scanBtn:SetPoint("BOTTOMLEFT", 12, 8)
  scanBtn:SetScript("OnClick", ns.StartScan)
  snipeBtn = FlatButton(frame, 110, "Sniper")
  snipeBtn:SetPoint("LEFT", scanBtn, "RIGHT", 8, 0)
  snipeBtn:SetScript("OnClick", ns.ToggleSniper)
  frame.snipeInfo = Font(frame, 10)
  frame.snipeInfo:SetPoint("LEFT", snipeBtn, "RIGHT", 10, 0)
  frame.snipeInfo:SetWidth(170)
  frame.snipeInfo:SetWordWrap(false)
  local legend = Font(frame, 10)
  legend:SetPoint("BOTTOMRIGHT", -14, 14)
  legend:SetJustifyH("RIGHT")
  legend:SetText("Strip = next 24 h:  |cff4f8fd0cheap|r  |cffe08a3adear|r  grey = no data  ·  /fh help")
  legend:SetTextColor(0.55, 0.58, 0.64)

  frame:SetScript("OnShow", function() ns.Refresh() end)
  frame:SetScript("OnDragStop", function(f)
    f:StopMovingOrSizing()
    local point, _, rel, x, y = f:GetPoint()
    ForeverHoursDB.pos = { point, rel, x, y }
    ForeverHoursDB.settings.dock = false   -- you moved it: stop docking to the AH
  end)
  C_Timer.NewTicker(1, function()
    if frame:IsShown() and (ns.scan.state ~= "idle" or ns.ahOpen or ns.waitingItems) then ns.Refresh() end
  end)
  frame:Hide()
end

local function Place()
  frame:ClearAllPoints()
  local ah = AuctionHouseFrame
  if ns.ahOpen and ns.Setting("dock") and ah and ah.IsShown and ah:IsShown() and ah.GetRight and ah:GetRight() then
    local right = ah:GetRight() * ah:GetEffectiveScale()
    local room = UIParent:GetRight() * UIParent:GetEffectiveScale()
    if right + W * frame:GetEffectiveScale() + 8 <= room then
      frame:SetPoint("TOPLEFT", ah, "TOPRIGHT", 6, 0)
      return
    end
  end
  local p = ForeverHoursDB.pos
  if p then frame:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else frame:SetPoint("CENTER") end
end

function ns.Show(tab)
  if not frame then Build() end
  Place()
  if tab then active = tab offset = 0 end
  frame:Show()
  ns.Refresh()
end

function ns.Toggle()
  if frame and frame:IsShown() then frame:Hide() else ns.Show() end
end

-------------------------------------------------------------------- auction house button
-- A small button under the Blizzard AH window that opens ForeverHours and shows the scan state.
local ahButton
function ns.OnAHShow()
  local ah = AuctionHouseFrame
  if ah and not ahButton then
    ahButton = CreateFrame("Button", nil, ah)
    ahButton:SetSize(170, 26)
    ahButton:SetPoint("TOPRIGHT", ah, "BOTTOMRIGHT", 0, -2)
    ahButton.bg = Tex(ahButton, "BACKGROUND", 0.055, 0.063, 0.08, 0.95)
    ahButton.bg:SetAllPoints()
    ahButton.line = Tex(ahButton, "BORDER", ACCENT[1], ACCENT[2], ACCENT[3], 1)
    ahButton.line:SetPoint("TOPLEFT") ahButton.line:SetPoint("TOPRIGHT") ahButton.line:SetHeight(1)
    ahButton.hl = Tex(ahButton, "HIGHLIGHT", 1, 1, 1, 0.06)
    ahButton.hl:SetAllPoints()
    ahButton.icon = ahButton:CreateTexture(nil, "ARTWORK")
    ahButton.icon:SetSize(20, 20)
    ahButton.icon:SetPoint("LEFT", 4, 0)
    ahButton.icon:SetTexture(ns.ICON)
    ahButton.text = Font(ahButton, 11)
    ahButton.text:SetPoint("LEFT", ahButton.icon, "RIGHT", 6, 0)
    ahButton:SetScript("OnClick", function() ns.Toggle() end)
    C_Timer.NewTicker(1, function()
      if not ahButton:IsShown() then return end
      local cd = ns.ScanCooldown()
      ahButton.text:SetText("|cff4fc3f7Forever|rHours  " .. (cd > 0 and format("%sscan %d:%02d|r", DIM, floor(cd / 60), cd % 60) or (GOOD .. "scan ready|r")))
    end)
  end
end

-------------------------------------------------------------------- minimap button and addon menu
-- No libraries: a round button on the minimap edge. Drag to move it, right-click for status.
local function MinimapButton()
  if not Minimap or ForeverHoursDB.minimap and ForeverHoursDB.minimap.hide then return end
  ForeverHoursDB.minimap = ForeverHoursDB.minimap or { angle = 200 }
  local b = CreateFrame("Button", "ForeverHoursMinimapButton", Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  local icon = b:CreateTexture(nil, "BACKGROUND")
  icon:SetSize(21, 21)
  icon:SetPoint("CENTER", 0, 1)
  icon:SetTexture(ns.ICON_ROUND)
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  local function Position()
    local a = math.rad(ForeverHoursDB.minimap.angle)
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * 80, math.sin(a) * 80)
  end
  Position()
  b:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local px, py = GetCursorPosition()
      local sc = Minimap:GetEffectiveScale()
      ForeverHoursDB.minimap.angle = math.deg(math.atan2(py / sc - my, px / sc - mx))
      Position()
    end)
  end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  b:SetScript("OnClick", function(_, button)
    if button == "RightButton" then ns.Show("status") else ns.Toggle() end
  end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("|cff4fc3f7Forever|rHours")
    GameTooltip:AddLine("Created by Baj", 0.55, 0.58, 0.64)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: open / close", 1, 1, 1)
    GameTooltip:AddLine("Right-click: status", 1, 1, 1)
    GameTooltip:AddLine("Drag: move    /fh minimap: hide", 0.55, 0.58, 0.64)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  ns.minimapButton = b
end

-- Addon compartment (the addons button by the minimap), set in the .toc
function ForeverHours_OnCompartmentClick() ns.Toggle() end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function() MinimapButton() end)

-------------------------------------------------------------------- item tooltips
function ns.AddHourLines(tooltip, id, full)
  local ok, s = pcall(function() return ns.Store():Stats(id, ns.Now()) end)
  s = ok and s
  if not s then return end
  local now = ns.Now()
  tooltip:AddLine(" ")
  tooltip:AddDoubleLine("|cff4fc3f7ForeverHours|r", "usually " .. Money(s.usual), 1, 1, 1, 1, 1, 1)
  local pat, n = ns.Pattern(s)
  if pat and pat.gapPct < 3 then
    tooltip:AddLine(DIM .. format("Steady price across the day (%d/24 h known)", n) .. "|r")
  elseif pat then
    tooltip:AddDoubleLine(GOOD .. "Cheapest at " .. HourText(pat.lowH, now) .. "|r", Money(pat.lowPrice) .. "  " .. Pct(pat.lowPct), 1, 1, 1, 1, 1, 1)
    tooltip:AddDoubleLine(BAD .. "Dearest at " .. HourText(pat.highH, now) .. "|r", Money(pat.highPrice) .. "  " .. Pct(pat.highPct), 1, 1, 1, 1, 1, 1)
    tooltip:AddDoubleLine(DIM .. "Daily swing|r", WARN .. pat.gapPct .. "%|r  " .. DIM .. "(" .. n .. "/24 h known)|r", 1, 1, 1, 1, 1, 1)
    if full then
      local hrs = {}
      for h = 0, 23 do if s.hours[h] then hrs[#hrs + 1] = h end end
      table.sort(hrs, function(a, b) return s.hours[a] < s.hours[b] end)
      tooltip:AddLine(DIM .. "Typical lowest price by hour (your time), cheapest first:|r")
      for i = 1, #hrs, 2 do
        local a, b = hrs[i], hrs[i + 1]
        local function cell(h) return format("%s  %s %s", HourText(h, now), Money(floor(s.base * s.hours[h] / 100 + 0.5)), DIM .. Pct(s.hours[h]) .. "|r") end
        tooltip:AddDoubleLine(cell(a), b and cell(b) or "", 1, 1, 1, 1, 1, 1)
      end
    end
  else
    tooltip:AddLine(DIM .. format("Best hours: need more days (%d/%d hours of the day known)", n or 0, ns.MIN_HOURS_FOR_PATTERN) .. "|r")
  end
  if s.turn > 0 then tooltip:AddDoubleLine(DIM .. "Leaving AH per day|r", DIM .. "~" .. s.turn .. "|r", 1, 1, 1, 1, 1, 1) end
  tooltip:AddDoubleLine(DIM .. "Seen|r", DIM .. format("%d hours over %d days|r  ", s.nobs, s.days) .. ns.ConfLabel(s.conf), 1, 1, 1, 1, 1, 1)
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

-------------------------------------------------------------------- item names arriving
local ev = CreateFrame("Frame")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:SetScript("OnEvent", function() if ns.waitingItems then ns.RefreshSoon() end end)

-------------------------------------------------------------------- slash commands
local function ParseMoney(str)
  local total, found = 0, false
  for n, u in str:lower():gmatch("(%d+)%s*([gsc]?)") do
    found = true
    n = tonumber(n)
    total = total + (u == "g" and n * 10000 or u == "s" and n * 100 or n)
  end
  return found and total or nil
end

local HELP = {
  "|cff8a93a3ForeverHours, created by Baj|r",
  "/fh - open/close    /fh deals | buy | sell | farm | flip | status",
  "/fh scan - full AH scan (AH open; once per 15 min)    /fh snipe - sniper on/off",
  "/fh hours N - Buy looks N hours ahead    /fh pct N - cheap = N% under usual",
  "/fh deal N - deals need N% profit after cut    /fh flip N - flips need an N% gap",
  "/fh cut N|auto - AH cut (auto: 5% faction, 15% Blackwater)    /fh min 10s - ignore cheaper items",
  "/fh sound - sniper beep on/off    /fh tooltip - tooltip lines on/off    /fh autoopen - open with the AH",
  "/fh dock - dock beside the AH on/off    /fh minimap - minimap button on/off",
  "/fh reset - delete the price history for this auction house",
  "In the list: click = search the AH, star = watch (sniper searches it first), Shift-click = link",
}

SLASH_FOREVERHOURS1 = "/fh"
SLASH_FOREVERHOURS2 = "/foreverhours"
SlashCmdList.FOREVERHOURS = function(msg)
  local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  local S = ForeverHoursDB.settings
  local n = tonumber(arg)
  local TABS = { deals = 1, buy = 1, sell = 1, farm = 1, flip = 1, status = 1 }
  if cmd == "" then ns.Toggle()
  elseif TABS[cmd] and arg == "" then ns.Show(cmd)
  elseif cmd == "scan" then ns.StartScan()
  elseif cmd == "snipe" or cmd == "sniper" then ns.ToggleSniper()
  elseif cmd == "hours" and n then S.lookahead = max(0, min(12, floor(n))) ns.Print("Buy window: now + " .. S.lookahead .. " h.")
  elseif cmd == "pct" and n then S.buyPct = max(1, min(60, floor(n))) ns.Print("cheap = " .. S.buyPct .. "% under usual.")
  elseif cmd == "deal" and n then S.dealPct = max(0, min(200, floor(n))) ns.Print("deals need " .. S.dealPct .. "% profit after the cut.")
  elseif cmd == "flip" and n then S.flipPct = max(1, min(300, floor(n))) ns.Print("flips need a " .. S.flipPct .. "% gap.")
  elseif cmd == "cut" then
    if n then S.cutPct = max(0, min(50, n)) else S.cutPct = false end
    ns.Print("AH cut: " .. ns.CutPct() .. "%" .. (S.cutPct and "" or " (automatic)") .. ".")
  elseif cmd == "min" and ParseMoney(arg) then S.minPrice = ParseMoney(arg) ns.Print("ignoring items under " .. Money(S.minPrice) .. ".")
  elseif cmd == "turn" and n then S.minTurn = max(0, n) ns.Print("minimum leaving AH per day: " .. S.minTurn .. ".")
  elseif cmd == "sound" then S.sound = not ns.Setting("sound") ns.Print("sniper sound " .. (S.sound and "on" or "off") .. ".")
  elseif cmd == "tooltip" then S.tooltip = not ns.Setting("tooltip") ns.Print("tooltip lines " .. (S.tooltip and "on" or "off") .. ".")
  elseif cmd == "minimap" then
    ForeverHoursDB.minimap = ForeverHoursDB.minimap or { angle = 200 }
    ForeverHoursDB.minimap.hide = not ForeverHoursDB.minimap.hide
    if ns.minimapButton then ns.minimapButton:SetShown(not ForeverHoursDB.minimap.hide) end
    if not ForeverHoursDB.minimap.hide and not ns.minimapButton then MinimapButton() end
    ns.Print("minimap button " .. (ForeverHoursDB.minimap.hide and "hidden" or "shown") .. ".")
  elseif cmd == "dock" then S.dock = not ns.Setting("dock") ns.Print("dock beside the AH: " .. (S.dock and "on" or "off") .. ".")
  elseif cmd == "autoopen" then S.openWithAH = not ns.Setting("openWithAH") ns.Print("open with the AH: " .. (S.openWithAH and "on" or "off") .. ".")
  elseif cmd == "reset" then
    if arg == "yes" then
      ForeverHoursDB.houses[ns.HouseKey()] = {}
      ns.ResetStore()
      ns.Print("price history for " .. ns.HouseName() .. " deleted.")
    else
      ns.Print("this deletes all price history for " .. ns.HouseName() .. ". Type |cffffc857/fh reset yes|r to confirm.")
    end
  else
    for _, line in ipairs(HELP) do ns.Print(line) end
  end
  ns.Invalidate()
  ns.Refresh()
end
