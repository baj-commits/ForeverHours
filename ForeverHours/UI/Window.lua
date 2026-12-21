-- ForeverHours: the main window. Created by Baj.
local _, ns = ...

local floor, format, max, min = math.floor, string.format, math.max, math.min
local ACCENT, GOOD, WARN, DIM = ns.ACCENT, ns.GOOD, ns.WARN, ns.DIM
local Money, Tex, Font, FlatButton = ns.Money, ns.Tex, ns.Font, ns.FlatButton
local W, H = 740, 560
local ROW_H, ROWS = ns.ROW_H, 7

local frame, rows, tabs, list, offset = nil, {}, {}, {}, 0
local active

local TABS = {
  { key = "deals", label = "Deals" },
  { key = "shop", label = "Shopping list" },
  { key = "sell", label = "My Bags" },
  { key = "farm", label = "Farming" },
  { key = "help", label = "Help" },
  { key = "flip", label = "Flip", advanced = true },   -- last, so hiding it leaves no gap
}

-- What each tab's list is made from (see ns.Changed). Nothing else makes it rebuild or redraw.
local DEPENDS = {
  deals = { deals = true, watch = true, settings = true, house = true },
  shop = { watch = true, prices = true, settings = true, house = true },
  sell = { bags = true, mine = true, prices = true, watch = true, settings = true, house = true },
  farm = { farm = true, scan = true, watch = true, settings = true, house = true },
  flip = { flip = true, scan = true, watch = true, settings = true, house = true },
  help = { scan = true, prices = true, settings = true, house = true },
}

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

local function HelpBody(sum, ctx)
  local now = ctx.now
  local L = {}
  local function add(k, v) L[#L + 1] = format("%s%s:|r  %s", DIM, k, v) end
  add("Your auction house", ns.HouseName() .. DIM .. (ns.rulesKnown and "  (from your character)" or "  (ruleset not reported - assumed Normal)") .. "|r")
  add("Items learned", format("%d  ·  %d hours of prices over %d days", ns.ItemCount(), sum.hours, sum.days))
  L[#L + 1] = " "
  L[#L + 1] = (ns.GettingStarted(sum, now))
  L[#L + 1] = " "
  L[#L + 1] = DIM .. "The bar under items is the next 24 hours: |cff4f8fd0blue = cheap|r, |cffe08a3aorange = pricey|r. Hours are your local time."
  L[#L + 1] = DIM .. "Profits count the AH fee (5%, Blackwater 15%), posting a little under the cheapest, and lost deposits."
  L[#L + 1] = DIM .. "Stars are shared by all your auction houses."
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

-------------------------------------------------------------------- keeping it up to date
-- The clock, the scan button and the sniper button. Cheap: it never touches the lists.
local shown = {}
local function Set(fs, text) if shown[fs] ~= text then shown[fs] = text fs:SetText(text) end end

local function UpdateBar()
  if not frame or not frame:IsShown() then return end
  Set(headerSub, format("%s  ·  %s your time", ns.HouseName(), date("%a %H:%M", ns.Now())))
  local st = ns.scan.state
  local cd = ns.ScanCooldown()
  local ready = false
  if st == "reading" or st == "saving" then
    Set(scanBtn, format("%s %d%%", ns.scan.label, ns.scan.total > 0 and floor(100 * ns.scan.done / ns.scan.total) or 0))
  elseif st == "waiting" then Set(scanBtn, "Scanning...")
  elseif not ns.ahOpen then Set(scanBtn, "Scan")
  elseif cd > 0 then Set(scanBtn, format("Next scan %d:%02d", floor(cd / 60), cd % 60))
  else ready = true Set(scanBtn, "Scan  (ready)") end
  if ready then
    scanBtn:Enable()
    scanBtn.bg:SetColorTexture(0.37, 0.83, 0.55, 0.32)
  else
    scanBtn:Disable()
    scanBtn.bg:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.18)
  end
  local sn = ns.sniper
  Set(snipeBtn, sn.active and "Stop sniper" or "Sniper")
  if sn.active then snipeBtn.bg:SetColorTexture(0.9, 0.35, 0.3, 0.35)
  else snipeBtn.bg:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.18) end
  if ns.ahOpen then snipeBtn:Enable() else snipeBtn:Disable() end
  Set(frame.snipeInfo, sn.active and (DIM .. (sn.status or ("searching: " .. (sn.current or "..."))) .. "|r") or "")
end
ns.OnScanState = UpdateBar

-- The rows on screen, from the current list.
local function PaintRows(now)
  local maxOff = max(0, #list - ROWS)
  if offset > maxOff then offset = maxOff end
  local stats = ns.GetStats()
  ns.waitingItems = false
  for i = 1, ROWS do ns.FillRow(rows[i], list[offset + i], now, stats, active) end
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
end

-- items, total value (My Bags only), still being worked out
local function BuildList(ctx)
  if active == "deals" then return ns.DealList()
  elseif active == "shop" then return ns.BuildShop(ForeverHoursDB.watch, ns.GetStats(), ctx)
  elseif active == "sell" then
    local items = ns.BuildUndercut(ns.mine, ns.GetStats(), ctx)
    local bags, total = ns.BuildSell(ns.BagItems(), ns.GetStats(), ctx)
    for _, r in ipairs(bags) do items[#items + 1] = r end
    return items, total
  elseif active == "farm" or active == "flip" then
    local items, busy = ns.BackgroundList(active)
    return items, nil, busy
  end
  return {}
end

function ns.Refresh()
  if not frame or not frame:IsShown() then return end
  UpdateBar()
  local sum = ns.Store():Summary(ns.Now())
  local ctx = ns.Context(sum)
  local notes, level = ns.HistoryNotes(sum)
  local now = ctx.now
  if not active then active = (select(2, ns.GettingStarted(sum, now)) < 2) and "help" or "deals" end
  if active == "flip" and not ns.Setting("advanced") then active = "deals" end

  local items, total, busy = BuildList(ctx)
  list = items

  local intro = INTRO[active]
  if active == "deals" then intro = format(intro, ctx.dealPct, ctx.cutPct)
  elseif active == "sell" then intro = format(intro, Money(total or 0))
  elseif active == "flip" then intro = format(intro, ctx.cutPct) end
  local lines = {}
  if intro ~= "" then lines[1] = intro end
  if active ~= "help" and active ~= "deals" and notes[1] then lines[#lines + 1] = WARN .. notes[1] .. "|r" end
  if busy then lines[#lines + 1] = DIM .. "updating prices...|r" end
  notesText:SetText(table.concat(lines, "\n"))

  for k, t in pairs(tabs) do t:SetActive(k == active) end
  tabs.flip:SetShown(ns.Setting("advanced") and true or false)

  local help = active == "help"
  if help then statusText:SetText(HelpBody(sum, ctx)) end
  statusText:SetShown(help)
  statusLogo:SetShown(help)
  PaintRows(now)

  if not help and #list == 0 then
    local why
    if busy then why = "Updating prices..."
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
  frame.count:SetText(not help and #list > 0 and format("%d items", #list) or "")
end

local pending
function ns.RefreshSoon()
  if pending or not frame or not frame:IsShown() then return end
  pending = true
  C_Timer.After(0.4, function() pending = false ns.Refresh() end)
end

-- Something changed: refresh only if the open tab is made from it.
function ns.OnChanged(...)
  local depends = DEPENDS[active or "help"]
  for i = 1, select("#", ...) do
    if depends[select(i, ...)] then return ns.RefreshSoon() end
  end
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
    PaintRows(ns.Now())
  end)
  for i = 1, ROWS do rows[i] = ns.CreateRow(body, i) end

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

  frame:SetScript("OnDragStop", function(f)
    f:StopMovingOrSizing()
    local point, _, rel, px, py = f:GetPoint()
    ForeverHoursDB.pos = { point, rel, px, py }
    if f.SetUserPlaced then f:SetUserPlaced(false) end   -- we keep the position ourselves
    if ns.Setting("dock") then ns.Print("window moved - it won't dock beside the AH any more. /fh dock to turn docking back on.") end
    ForeverHoursDB.settings.dock = false   -- you moved it: stop docking to the AH
  end)
  -- the clock and buttons twice a second; the list itself every 5 minutes, because "now" moves on
  local slot = floor(ns.Now() / 300)
  C_Timer.NewTicker(0.5, function()
    if not frame:IsShown() then return end
    UpdateBar()
    if floor(ns.Now() / 300) ~= slot then slot = floor(ns.Now() / 300) ns.Refresh() end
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
  frame:Show()
  ns.Refresh()
end

function ns.Toggle()
  if frame and frame:IsShown() then frame:Hide() else ns.Show() end
end

-------------------------------------------------------------------- the auction house opening and closing
function ns.OnAHShow()
  ns.AttachToAH()
  if ns.Setting("openWithAH") then ns.Show() else ns.Refresh() end
end
function ns.OnAHClosed() ns.Refresh() end
function ns.OnLogin() ns.UpdateMinimapButton() end

-- Item names arriving from the server: only matters if a row on screen is waiting for one.
local names = CreateFrame("Frame")
names:RegisterEvent("GET_ITEM_INFO_RECEIVED")
names:SetScript("OnEvent", function() if ns.waitingItems then ns.RefreshSoon() end end)
