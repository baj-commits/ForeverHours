-- ForeverHours: window, tooltip lines and slash commands. Created by Baj.
local ADDON, ns = ...

local floor, format = math.floor, string.format
local W, H = 740, 560
local ROW_H, ROWS = 50, 7
-- Media paths follow the folder the addon was installed under.
local MEDIA = "Interface\\AddOns\\" .. (ADDON or "ForeverHours") .. "\\Media\\"
ns.ICON = MEDIA .. "ForeverHours"
ns.ICON_ROUND = MEDIA .. "ForeverHoursRound"
ns.LOGO = MEDIA .. "ForeverHoursLogo"

BINDING_HEADER_FOREVERHOURS = "ForeverHours"
BINDING_NAME_FOREVERHOURS_SNIPERSTEP = "Next sniper search (one item per press)"
BINDING_NAME_FOREVERHOURS_TOGGLE = "Open / close ForeverHours"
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
local active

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
  GameTooltip:AddLine("|cff8a93a3Click: find it in the AH  ·  star: add to shopping list  ·  Shift-click: link|r")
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
  row.stripNote:SetWidth(150)
  row.stripNote:SetWordWrap(false)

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
      ns.Refresh()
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

local max, min = math.max, math.min

local TABS = {
  { key = "deals", label = "Deals" },
  { key = "shop", label = "Shopping list" },
  { key = "sell", label = "My Bags" },
  { key = "farm", label = "Farming" },
  { key = "help", label = "Help" },
  { key = "flip", label = "Flip", advanced = true },   -- last, so hiding it leaves no gap
}

-- "Cheapest 03:00 80s · Priciest 21:00 1g 25s · swing 56%"
local function PatternText(r, now)
  if not r.lowH then return DIM .. "best hours: still learning|r" end
  if r.gapPct < 3 then return DIM .. "same price all day|r" end
  return format("%sCheapest %s|r %s  %s·|r  %sPriciest %s|r %s  %s·|r  swing %s%d%%|r",
    GOOD, HourText(r.lowH, now), Money(r.lowPrice), DIM, BAD, HourText(r.highH, now), Money(r.highPrice), DIM,
    WARN, r.gapPct)
end

local function Ago(ts, now)
  local m = floor((now - ts) / 60)
  if m < 60 then return m .. " min ago" end
  return floor(m / 60) .. " h ago"
end

local function Days(d)
  if not d then return "" end
  if d == math.huge then return "hardly sells" end
  if d < 1 then return "sells within a day" end
  return format("sells in ~%.0f days", d)
end

local function Under(p) return format("%d%% under normal", p) end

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
  row.line2:SetText(r.unknown and (DIM .. "no prices seen yet|r") or PatternText(r, now))
  local s = stats[r.id]
  if s and r.lowH then PaintStrip(row.strip, s, now) row.strip:Show() else row.strip:Hide() end
  local extra = s and ((ns.TrendText(s) ~= "" and ns.TrendText(s) .. "  " or "") .. ns.ConfLabel(s.conf)) or ""
  row.stripNote:SetText(extra)
  if ns.ahOpen then row.find:Enable() row.find.t:SetTextColor(1, 1, 1) else row.find:Disable() row.find.t:SetTextColor(0.45, 0.47, 0.5) end

  if active == "deals" then
    row.value:SetText(GOOD .. "+|r" .. Money(r.profit) .. DIM .. " profit|r")
    local qty = r.exact and r.qty or 1
    if r.vendor then
      row.valueSub:SetText(format("Buy %d at %s · a vendor pays %s", qty, Money(r.price), Money(r.vendorPrice)))
    else
      row.valueSub:SetText(format("Buy %d at %s (%s) · resell at %s", qty, Money(r.price),
        r.discount and Under(r.discount) or "cheap", Money(r.post)))
    end
    local label = r.external and (ns.ExternalText(r.external, r.extAge, true) .. DIM .. " · sales speed unknown|r")
      or (s and ns.ConfLabel(s.conf) or "")
    if label == "" and s then label = ns.TrendText(s) end
    row.stripNote:SetText(format("%s %s%s%s", r.src == "full scan" and "scan" or "seen", Ago(r.ts, now),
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
      row.value:SetText(Money(r.value) .. DIM .. format(" for %d|r", r.count))
      local adv
      if r.advice == "vendor" then adv = format("%sSell to a vendor|r (%s each)", WARN, Money(r.vendorEach))
      elseif r.advice == "nosale" then adv = format("%sHardly sells here|r - hold%s", WARN, r.vendorEach > 0 and (" or vendor (" .. Money(r.vendorEach) .. ")") or "")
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
        row.stripNote:SetText(DIM .. (r.postWhy or "") .. (r.days and (" · " .. Days(r.days)) or "") .. "|r")
      end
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
end

-------------------------------------------------------------------- getting started
local function Check(done, text) return (done and (GOOD .. "[x]|r ") or (DIM .. "[  ]|r ")) .. text end

function ns.GettingStarted(sum, now)
  local hoursOk = sum.hours >= ns.MIN_OBS_FOR_USUAL
  local patOk = sum.readyHours >= ns.MIN_HOURS_FOR_PATTERN
  local steps = {
    Check(sum.hours > 0, "Open the auction house and press |cff4fc3f7Scan|r"),
    Check(hoursOk, format("Learn normal prices - scan at %d different hours  (%d/%d)", ns.MIN_OBS_FOR_USUAL,
      min(sum.hours, ns.MIN_OBS_FOR_USUAL), ns.MIN_OBS_FOR_USUAL)),
    Check(sum.turnReady, format("Learn what sells - scan every 15-30 min for an hour  (%d/60 min)", min(sum.watchedMin or 0, 60))),
    Check(patOk, format("Learn the best hours - scan at the same times on %d different days  (%d/%d)",
      ns.MIN_DAYS_PER_HOUR, min(sum.readyHours, ns.MIN_HOURS_FOR_PATTERN), ns.MIN_HOURS_FOR_PATTERN)),
  }
  local done = (sum.hours > 0 and 1 or 0) + (hoursOk and 1 or 0) + (sum.turnReady and 1 or 0) + (patOk and 1 or 0)
  local L = { format("|cffffffffGetting started  %d/4|r", done) }
  for _, l in ipairs(steps) do L[#L + 1] = l end
  local fill = ns.HoursToFill(sum.hourCounts or {}, now, 5)
  if #fill > 0 and done < 4 then L[#L + 1] = DIM .. "Good times to scan next:|r " .. table.concat(fill, ", ") end
  return table.concat(L, "\n"), done
end

-------------------------------------------------------------------- content
local listCache = {}
local statusLogo
local notesText, headerSub, statusText, emptyText, scanBtn, snipeBtn, scrollThumb

local INTRO = {
  deals = "Cheap listings to buy now and resell for %d%%+ profit after the %d%% AH fee. Click one to find it.",
  shop = "Your starred items: when they're cheap. Star any item in a list to add it.",
  sell = "What your bags are worth and what to post them at. Total %s.",
  farm = "Trade goods worth gathering: what you could make a day selling about a quarter of what the market buys.",
  flip = "Cheap at one hour, pricey at another. Buy, then resell later (after the %d%% AH fee).",
  help = "",
}

local function HelpBody(stats, sum, ctx)
  local now = ctx.now
  local L = {}
  local function add(k, v) L[#L + 1] = format("%s%s:|r  %s", DIM, k, v) end
  add("Your auction house", ns.HouseName() .. DIM .. (ns.rulesKnown and "  (from your character)" or "  (ruleset not reported - assumed Normal)") .. "|r")
  local n = 0
  for _ in pairs(stats) do n = n + 1 end
  add("Items learned", format("%d  ·  %d hours of prices over %d days  ·  next scan %s", n, sum.hours, sum.days,
    ns.ScanCooldown() > 0 and format("in %d:%02d", floor(ns.ScanCooldown() / 60), ns.ScanCooldown() % 60) or "ready"))
  L[#L + 1] = " "
  L[#L + 1] = (ns.GettingStarted(sum, now))
  L[#L + 1] = " "
  L[#L + 1] = DIM .. "The bar under items is the next 24 hours: |cff4f8fd0blue = cheap|r, |cffe08a3aorange = pricey|r. Hours are your local time."
  L[#L + 1] = DIM .. "Profits count the AH fee (5%, Blackwater 15%), posting a little under the cheapest, and lost deposits."
  L[#L + 1] = DIM .. "After a daylight-saving change, best hours can be an hour off for about two weeks. Stars are shared by all your auction houses."
  if ns.Setting("advanced") then
    L[#L + 1] = " "
    L[#L + 1] = format("%sSettings:|r cheap = %d%% under (/fh pct) · deals %d%%+ profit (/fh deal) · flip swing %d%% (/fh flip) · "
      .. "fee %d%% (/fh fee) · ignore under %s (/fh min) · look %d h ahead (/fh hours)", DIM, ctx.buyPct, ctx.dealPct,
      ctx.flipPct, ctx.cutPct, Money(ctx.minPrice), ctx.lookahead)
  else
    L[#L + 1] = DIM .. "More options: /fh advanced  ·  all commands: /fh help"
  end
  return table.concat(L, "\n")
end

function ns.Refresh()
  if not frame or not frame:IsShown() then return end
  ns.waitingItems = false
  local stats = ns.GetStats()
  local sum = ns.Store():Summary(ns.Now())
  local ctx = ns.Context(sum)
  local notes, level = ns.HistoryNotes(sum)
  local now = ctx.now
  if not active then active = (select(2, ns.GettingStarted(sum, now)) < 2) and "help" or "deals" end
  if active == "flip" and not ns.Setting("advanced") then active = "deals" end
  headerSub:SetText(format("%s  ·  %s your time", ns.HouseName(), date("%a %H:%M", now)))

  -- lists are rebuilt only when data, tab or settings change, or every 5 minutes
  local items, total
  local key = active .. ":" .. ns.version .. ":" .. floor(now / 300)
  if listCache.key == key then
    items, total = listCache.items, listCache.total
  else
    if active == "deals" then items = ns.DealList()
    elseif active == "shop" then items = ns.BuildShop(ForeverHoursDB.watch, stats, ctx)
    elseif active == "sell" then
      local under = ns.BuildUndercut(ns.mine, stats, ctx)
      local bags
      bags, total = ns.BuildSell(ns.BagItems(), stats, ctx)
      items = under
      for _, r in ipairs(bags) do items[#items + 1] = r end
    elseif active == "farm" then items = ns.BuildFarm(stats, ctx)
    elseif active == "flip" then items = ns.BuildFlip(stats, ctx) end
    listCache = { key = key, items = items, total = total }
  end

  local intro = INTRO[active]
  if active == "deals" then intro = format(intro, ctx.dealPct, ctx.cutPct)
  elseif active == "sell" then intro = format(intro, Money(total or 0))
  elseif active == "flip" then intro = format(intro, ctx.cutPct) end
  local lines = {}
  if intro ~= "" then lines[1] = intro end
  if active ~= "help" and active ~= "deals" and notes[1] then lines[#lines + 1] = WARN .. notes[1] .. "|r" end
  if ns.crunching then lines[#lines + 1] = DIM .. "updating prices...|r" end
  notesText:SetText(table.concat(lines, "\n"))

  for k, t in pairs(tabs) do t:SetActive(k == active) end
  tabs.flip:SetShown(ns.Setting("advanced") and true or false)

  if active == "help" then
    list = {}
    statusText:SetText(HelpBody(stats, sum, ctx))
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

  if active ~= "help" and #list == 0 then
    local why
    if ns.crunching then why = "Updating prices..."
    elseif active == "shop" then why = "Nothing starred yet. Click the star on any item in Deals or My Bags to add it here."
    elseif level == "none" or level == "thin" then why = (ns.GettingStarted(sum, now))
    elseif active == "deals" then
      why = ns.ahOpen and "No deals found yet. Press Scan, or turn on Sniper to keep looking."
        or "Open the auction house, then press Scan or Sniper."
    elseif active == "sell" then why = "Nothing in your bags that the AH buys yet (or no prices learned for it)."
    elseif active == "farm" and not ctx.hasTurnover then
      why = (ns.GettingStarted(sum, now))
    elseif active == "flip" and level == "nohours" then why = (ns.GettingStarted(sum, now))
    else why = "Nothing great right now. Check back later, or scan at a different time of day." end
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
  frame.count:SetText(active ~= "help" and #list > 0 and format("%d items", #list) or "")

  local st = ns.scan.state
  if st == "reading" or st == "saving" then
    scanBtn:SetText(format("%s %d%%", ns.scan.label, ns.scan.total > 0 and floor(100 * ns.scan.done / ns.scan.total) or 0))
    scanBtn:Disable()
  elseif st == "waiting" then scanBtn:SetText("Scanning...") scanBtn:Disable()
  elseif not ns.ahOpen then scanBtn:SetText("Scan") scanBtn:Disable()
  else
    local cd = ns.ScanCooldown()
    if cd > 0 then scanBtn:SetText(format("Next scan %d:%02d", floor(cd / 60), cd % 60)) scanBtn:Disable()
    else scanBtn:SetText("Scan  (ready)") scanBtn:Enable() end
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
  local widths = { deals = 76, shop = 116, sell = 92, farm = 86, help = 66, flip = 60 }
  for _, t in ipairs(TABS) do
    MakeTab(frame, t.key, t.label, x)
    tabs[t.key]:SetWidth(widths[t.key])
    x = x + widths[t.key] + 4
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
  statusText = Font(body, 11)
  statusText:SetPoint("TOPLEFT", 10, -4)
  statusText:SetPoint("TOPRIGHT", -150, -4)
  statusText:SetSpacing(3)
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
  legend:SetText("Bar = next 24 h:  |cff4f8fd0blue cheap|r  ·  |cffe08a3aorange pricey|r  ·  /fh help")
  legend:SetTextColor(0.55, 0.58, 0.64)

  frame:SetScript("OnShow", function() ns.Refresh() end)
  frame:SetScript("OnDragStop", function(f)
    f:StopMovingOrSizing()
    local point, _, rel, x, y = f:GetPoint()
    ForeverHoursDB.pos = { point, rel, x, y }
    if f.SetUserPlaced then f:SetUserPlaced(false) end   -- we keep the position ourselves
    if ns.Setting("dock") then ns.Print("window moved - it won't dock beside the AH any more. /fh dock to turn docking back on.") end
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
    local function scale(f) return (f.GetEffectiveScale and f:GetEffectiveScale()) or 1 end
    local right = ah:GetRight() * scale(ah)
    local room = (UIParent:GetRight() or 0) * scale(UIParent)
    if right + W * scale(frame) + 8 <= room then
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
  if tab == "status" then active = "help" end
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
    ahButton.text:SetText("|cff4fc3f7Forever|rHours")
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
    local radius = ((Minimap.GetWidth and Minimap:GetWidth()) or 140) / 2 + 10
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * radius, math.sin(a) * radius)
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
    if button == "RightButton" then ns.Show("help") else ns.Toggle() end
  end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("|cff4fc3f7Forever|rHours")
    GameTooltip:AddLine("Created by Baj", 0.55, 0.58, 0.64)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: open / close", 1, 1, 1)
    GameTooltip:AddLine("Right-click: help", 1, 1, 1)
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

-------------------------------------------------------------------- price helper in the AH's own sell window
-- When you put an item into Blizzard's sell window, a small panel suggests a price and how fast it
-- sells. "Use" fills the price box; you still press Post yourself.
local helpers = {}
local function SellHelper(sellFrame)
  if not sellFrame or helpers[sellFrame] then return end
  local p = CreateFrame("Frame", nil, sellFrame)
  p:SetSize(260, 52)
  p:SetPoint("TOPLEFT", sellFrame, "BOTTOMLEFT", 0, -4)
  p.bg = Tex(p, "BACKGROUND", 0.055, 0.063, 0.08, 0.95) p.bg:SetAllPoints()
  p.line = Tex(p, "BORDER", ACCENT[1], ACCENT[2], ACCENT[3], 1)
  p.line:SetPoint("TOPLEFT") p.line:SetPoint("TOPRIGHT") p.line:SetHeight(1)
  p.icon = p:CreateTexture(nil, "ARTWORK") p.icon:SetSize(18, 18) p.icon:SetPoint("TOPLEFT", 6, -6) p.icon:SetTexture(ns.ICON)
  p.t1 = Font(p, 11) p.t1:SetPoint("TOPLEFT", p.icon, "TOPRIGHT", 6, -1) p.t1:SetWidth(170) p.t1:SetWordWrap(false)
  p.t2 = Font(p, 10) p.t2:SetPoint("TOPLEFT", p.t1, "BOTTOMLEFT", 0, -4) p.t2:SetWidth(230) p.t2:SetWordWrap(false)
  p.t2:SetTextColor(0.6, 0.63, 0.7)
  p.use = FlatButton(p, 54, "Use")
  p.use:SetPoint("TOPRIGHT", -6, -6)
  p.use:SetScript("OnClick", function()
    if p.price and sellFrame.PriceInput and sellFrame.PriceInput.SetAmount then
      pcall(sellFrame.PriceInput.SetAmount, sellFrame.PriceInput, p.price)
      if sellFrame.UpdatePostState then pcall(sellFrame.UpdatePostState, sellFrame) end
    end
  end)
  p:Hide()
  helpers[sellFrame] = p
  local function Update(self, itemLocation)
    local loc = itemLocation or (self.GetItem and self:GetItem())
    p.frame, p.loc = self, loc
    local link = loc and C_Item and C_Item.GetItemLink and select(2, pcall(C_Item.GetItemLink, loc))
    local key = type(link) == "string" and ns.KeyFromLink(link)
    local ctx = ns.Context()
    local s = key and ns.StatsOr(ns.Store():Stats(key, ns.Now()), ctx, key)
    if not s then
      if key then p.t1:SetText("|cff4fc3f7ForeverHours|r: no prices learned yet") p.t2:SetText("Scan the AH to learn this item") p.use:Hide() p:Show()
      else p:Hide() end
      return
    end
    local live = ns.live[key]
    local price, why, _, stale = ns.PostPrice(s, ctx.ladder and ctx.ladder[key], live and ctx.now - live.ts <= 3600 and live.price or nil)
    p.price, p.key = price, key
    local vend = ns.VendorPrice(key) or 0
    local keep = ns.NetSale(key, s, ctx, price)
    local stack = 1
    if loc and C_Item and C_Item.GetStackCount then
      local ok, n = pcall(C_Item.GetStackCount, loc)
      if ok and type(n) == "number" and n > 0 then stack = n end
    end
    local ahead = 0
    local ladder = ctx.ladder and ctx.ladder[key]
    if ladder then for _, u in ipairs(ladder) do if u[1] <= price then ahead = ahead + u[2] end end end
    local days = ns.DaysToSell(s, ahead, stack)
    p.t1:SetText("Post at " .. Money(price) .. DIM .. "  (" .. why .. ")|r")
    local bits = { "you keep ~" .. Money(keep) }
    if s.external then bits[#bits + 1] = ns.ExternalText(s.external, s.extAge, true) end
    if days == math.huge then bits[#bits + 1] = WARN .. "hardly sells here|r"
    elseif days then bits[#bits + 1] = days < 1 and "sells within a day" or format("~%.0f days", days) end
    if vend >= keep and vend > 0 then bits[#bits + 1] = WARN .. "vendor pays more (" .. Money(vend) .. ")|r" end
    local pat = ns.Pattern(s)
    if pat and pat.gapPct >= 3 then bits[#bits + 1] = "priciest " .. HourText(pat.highH, ctx.now) end
    p.t2:SetText(table.concat(bits, " · "))
    p.use:Show()
    -- no recent listings: don't offer to fill in a guess
    if stale then p.use:Disable() else p.use:Enable() end
    p:Show()
  end
  p.Update = Update
  if hooksecurefunc and sellFrame.SetItem then hooksecurefunc(sellFrame, "SetItem", Update) end
  sellFrame:HookScript("OnHide", function() p:Hide() end)
end

-- Fresh listings for an item arrived (you clicked into it, or the sell window loaded them): update.
function ns.OnListingsUpdated(key)
  for sf, p in pairs(helpers) do
    if p:IsShown() and p.key == key and p.Update then pcall(p.Update, p.frame, p.loc) end
  end
end

local oldOnAHShow = ns.OnAHShow
function ns.OnAHShow()
  if oldOnAHShow then oldOnAHShow() end
  local ah = AuctionHouseFrame
  if ah then
    pcall(SellHelper, ah.CommoditiesSellFrame)
    pcall(SellHelper, ah.ItemSellFrame)
  end
end

-------------------------------------------------------------------- item tooltips
function ns.AddHourLines(tooltip, id, full)
  local ok, s = pcall(function() return ns.Store():Stats(id, ns.Now()) end)
  s = ok and s
  if not s then return end
  local now = ns.Now()
  tooltip:AddLine(" ")
  tooltip:AddDoubleLine("|cff4fc3f7ForeverHours|r", "normally " .. Money(ns.RefPrice(s)) .. (ns.TrendText(s) ~= "" and ("  " .. ns.TrendText(s)) or ""), 1, 1, 1, 1, 1, 1)
  local pat, n = ns.Pattern(s)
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

-------------------------------------------------------------------- item names arriving
local ev = CreateFrame("Frame")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:SetScript("OnEvent", function() if ns.waitingItems then ns.RefreshSoon() end end)

-------------------------------------------------------------------- slash commands
local function ParseMoney(str)
  local total, found = 0, false
  for ns_, u in str:lower():gmatch("(%d+%.?%d*)%s*([gsc]?)") do
    found = true
    local n = tonumber(ns_)
    total = total + math.floor((u == "g" and n * 10000 or u == "s" and n * 100 or n) + 0.5)
  end
  return found and total or nil
end

local HELP = {
  "|cff8a93a3ForeverHours, created by Baj|r",
  "/fh - open or close the window      /fh scan - scan the AH (once per 15 min)",
  "/fh snipe - sniper on or off         /fh advanced - show the Flip tab and settings",
  "/fh reset - forget the prices for this auction house      /fh help all - every command",
}
local HELP_ALL = {
  "/fh deals, /fh shop, /fh bags, /fh farm, /fh help - open a tab",
  "/fh pct N - cheap = N% under normal      /fh deal N - deals need N% profit",
  "/fh flip N - flips need an N% swing      /fh fee N or auto - AH fee (auto: 5%, Blackwater 15%)",
  "/fh min 10s - ignore cheaper items       /fh hours N - shopping list looks N hours ahead",
  "/fh sound, /fh tooltip, /fh autoopen, /fh dock, /fh minimap - turn each on or off",
  "/fh auctionator - use Auctionator's prices for items without enough history (on by default)",
  "/fh house normal/pvp/rp/rppvp/hardcore/auto - correct the detected ruleset",
  "Key binding (Keybindings > AddOns): ForeverHours - next sniper search, one item per press",
}

SLASH_FOREVERHOURS1 = "/fh"
SLASH_FOREVERHOURS2 = "/foreverhours"
SlashCmdList.FOREVERHOURS = function(msg)
  local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  local S = ForeverHoursDB.settings
  local n = tonumber(arg)
  local TABNAMES = { deals = "deals", shop = "shop", shopping = "shop", buy = "shop", sell = "sell", bags = "sell",
                     farm = "farm", farming = "farm", flip = "flip", status = "help" }
  if cmd == "" then ns.Toggle()
  elseif TABNAMES[cmd] and arg == "" then
    if TABNAMES[cmd] == "flip" and not ns.Setting("advanced") then
      ns.Print("Flip is an advanced tab - type /fh advanced to show it.")
    else
      ns.Show(TABNAMES[cmd])
    end
  elseif cmd == "house" then
    local map = { normal = "Normal", pve = "Normal", pvp = "PvP", rp = "RP", rppvp = "RP-PvP", ["rp-pvp"] = "RP-PvP",
                  hardcore = "Hardcore", hc = "Hardcore" }
    if map[arg] then
      ForeverHoursDB.rulesOverride[ns.CharKey()] = map[arg]
    elseif arg == "auto" then
      ForeverHoursDB.rulesOverride[ns.CharKey()] = nil
    else
      ns.Print("usage: /fh house normal, pvp, rp, rppvp, hardcore, or auto (detect from your character)")
    end
    ns.Detect()
    ns.Store()
    ns.Print("auction house: " .. ns.HouseName() .. (ns.rulesOverridden and " (set by you)" or " (detected)") .. ".")
  elseif cmd == "advanced" then
    S.advanced = not ns.Setting("advanced")
    ns.Print("advanced mode " .. (S.advanced and "on: Flip tab and settings shown." or "off."))
  elseif cmd == "scan" then ns.StartScan()
  elseif cmd == "snipe" or cmd == "sniper" then ns.ToggleSniper()
  elseif cmd == "hours" and n then S.lookahead = max(0, min(12, floor(n))) ns.Print("shopping list looks " .. S.lookahead .. " h ahead.")
  elseif cmd == "pct" and n then S.buyPct = max(1, min(60, floor(n))) ns.Print("cheap = " .. S.buyPct .. "% under usual.")
  elseif cmd == "deal" and n then S.dealPct = max(0, min(200, floor(n))) ns.Print("deals need " .. S.dealPct .. "% profit after the AH fee.")
  elseif cmd == "flip" and n then S.flipPct = max(1, min(300, floor(n))) ns.Print("flips need a " .. S.flipPct .. "% swing.")
  elseif cmd == "cut" or cmd == "fee" then
    if n then S.cutPct = max(0, min(50, n)) else S.cutPct = false end
    ns.Print("AH fee: " .. ns.CutPct() .. "%" .. (S.cutPct and "" or " (automatic)") .. ".")
  elseif cmd == "min" and ParseMoney(arg) then S.minPrice = ParseMoney(arg) ns.Print("ignoring items under " .. Money(S.minPrice) .. ".")
  elseif cmd == "turn" and n then S.minTurn = max(0, n) ns.Print("minimum leaving AH per day: " .. S.minTurn .. ".")
  elseif cmd == "sound" then S.sound = not ns.Setting("sound") ns.Print("sniper sound " .. (S.sound and "on" or "off") .. ".")
  elseif cmd == "auctionator" then
    S.auctionator = not ns.Setting("auctionator")
    ns.ClearExternal()
    local found = Auctionator and Auctionator.API and Auctionator.API.v1
    ns.Print("Auctionator prices for items without enough history: " .. (S.auctionator and "on" or "off") .. "."
      .. ((S.auctionator and not found) and " (Auctionator isn't loaded.)" or ""))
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
      ns.Invalidate()
    else
      ns.Print("this deletes all price history for " .. ns.HouseName() .. ". Type |cffffc857/fh reset yes|r to confirm.")
    end
  elseif cmd == "help" and arg == "all" then
    for _, line in ipairs(HELP) do ns.Print(line) end
    for _, line in ipairs(HELP_ALL) do ns.Print(line) end
  elseif cmd == "help" and arg == "" then
    for _, line in ipairs(HELP) do ns.Print(line) end
    ns.Show("help")
  else
    for _, line in ipairs(HELP) do ns.Print(line) end
  end
  -- settings change lists, not price statistics: rebuild the lists only
  ns.version = ns.version + 1
  ns.Refresh()
end
