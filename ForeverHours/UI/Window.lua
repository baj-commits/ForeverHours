-- ForeverHours: the main window. Created by Baj.
local _, ns = ...

local floor, format, max, min = math.floor, string.format, math.max, math.min
local GOOD, WARN, DIM = ns.GOOD, ns.WARN, ns.DIM
local Money, K, T = ns.Money, ns.UI, ns.Theme
local W, H = 740, 560
local ROW_H, ROWS = ns.ROW_H, 7

local frame, tabs, list, offset, rows = nil, nil, {}, 0, {}
local active

local TABS = {
  { "now", "Right now" }, { "deals", "Deals" }, { "shop", "Shopping list" }, { "sell", "My Bags" }, { "craft", "Crafting" }, { "farm", "Farming" },
  { "flip", "Flip" }, { "help", "Help" },
}

-- What each tab's list is made from (see ns.Changed). Nothing else makes it rebuild or redraw.
local DEPENDS = {
  now = { deals = true, dealsReady = true, bags = true, warm = true, mine = true, prices = true, watch = true, craft = true, recipes = true, farm = true,
    scan = true, settings = true, house = true },
  craft = { craft = true, prices = true, recipes = true, watch = true, settings = true, house = true },
  deals = { deals = true, dealsReady = true, watch = true, settings = true, house = true },
  shop = { watch = true, warm = true, prices = true, settings = true, house = true },
  sell = { bags = true, warm = true, mine = true, prices = true, watch = true, settings = true, house = true },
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
    Check(sum.hours > 0, "Open the auction house and press " .. T.Color("accent", "Scan")),
    Check(hoursOk, format("Learn normal prices - scan at %d different hours  (%d/%d)", ns.MIN_OBS_FOR_USUAL,
      min(sum.hours, ns.MIN_OBS_FOR_USUAL), ns.MIN_OBS_FOR_USUAL)),
    Check(sum.turnReady, format("Learn what sells - scan every 15-30 min for an hour  (%d/60 min)", min(sum.watchedMin or 0, 60))),
    Check(patOk, format("Learn the best hours - scan at the same times on %d different days  (%d/%d)",
      ns.MIN_DAYS_PER_HOUR, min(sum.readyHours, ns.MIN_HOURS_FOR_PATTERN), ns.MIN_HOURS_FOR_PATTERN)),
  }
  local done = (sum.hours > 0 and 1 or 0) + (hoursOk and 1 or 0) + (sum.turnReady and 1 or 0) + (patOk and 1 or 0)
  local L = { T.Color("text", format("Getting started  %d/4", done)) }
  for _, l in ipairs(steps) do L[#L + 1] = l end
  local fill = ns.HoursToFill(sum.hourCounts or {}, now, 5)
  if #fill > 0 and done < 4 then L[#L + 1] = DIM .. "Good times to scan next:|r " .. table.concat(fill, ", ") end
  return table.concat(L, "\n"), done
end

-------------------------------------------------------------------- content
local statusLogo
local notesText, headerSub, statusText, emptyText, scanBtn, snipeBtn, scrollBar, view

local INTRO = {
  now = "The best things you could do at this moment, and why.",
  craft = "What pays best of the recipes you know, after the auction fee. Open each profession once to add its recipes.",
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
  L[#L + 1] = format("%sThe bar under items is the next 24 hours:|r %s%s,|r %s%s. Hours are your local time.|r", DIM,
    T.Color("cheap", "blue = cheap"), DIM, T.Color("dear", "orange = pricey"), DIM)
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
  if ready ~= scanBtn:IsEnabled() then scanBtn:SetEnabled(ready) end
  local sn = ns.sniper
  Set(snipeBtn, sn.active and "Stop sniper" or "Sniper")
  snipeBtn:SetKind(sn.active and "danger" or nil)
  if (ns.ahOpen or false) ~= snipeBtn:IsEnabled() then snipeBtn:SetEnabled(ns.ahOpen or false) end
  Set(frame.snipeInfo, sn.active and (DIM .. (sn.status or ("searching: " .. (sn.current or "..."))) .. "|r") or "")
end
ns.On("scan", UpdateBar)

-- The rows on screen, from the current list.
local function PaintRows(now)
  local maxOff = max(0, #list - ROWS)
  if offset > maxOff then offset = maxOff end
  local ids = {}
  for i = 1, ROWS do ids[i] = list[offset + i] and list[offset + i].id end
  -- new items: their hour bars follow a moment later, when their history has been read in the background
  local stats = ns.Warm(ids) and ns.GetStats() or ns.ReadyStats()
  ns.waitingItems = false
  for i = 1, ROWS do ns.FillRow(rows[i], list[offset + i], now, stats, active) end
  view.total, view.offset = #list, offset
  scrollBar:Update()
end

-- items, total value (My Bags only), still being worked out
local function Bags(ctx)
  local bag, ids = ns.BagItems(), {}
  for i, b in ipairs(bag) do ids[i] = b.id end
  for _, a in ipairs(ns.mine or {}) do ids[#ids + 1] = a.key end
  local ready = ns.Warm(ids)
  local undercut = ns.BuildUndercut(ns.mine, ns.GetStats(), ctx)
  if not ready then return {}, {}, nil, true end
  return undercut, ns.BuildSell(bag, ns.GetStats(), ctx)
end

-- your starred items, still being worked out (the last list stays until then)
local starred, starredAt = {}, nil
local function Starred(ctx)
  local ids = {}
  for id in pairs(ForeverHoursDB.watch) do ids[#ids + 1] = id end
  local ready = ns.Warm(ids)
  if ready then starred, starredAt = ns.BuildShop(ForeverHoursDB.watch, ns.GetStats(), ctx), ns.Store()
  elseif starredAt ~= ns.Store() then starred = {} end   -- another auction house
  return starred, not ready
end

local function BuildList(ctx)
  if active == "now" then
    local undercut, bags, _, busy = Bags(ctx)
    local farm, busyFarm = ns.BackgroundList("farm")
    local craft, busyCraft = ns.CraftList()
    local deals, busyDeals = ns.ShownDeals()
    local shop, busyShop = Starred(ctx)
    -- the same advice as the Cancelling tab: not the ones better left up
    local cancel, advised = {}, {}
    for _, r in ipairs(#undercut > 0 and ns.CancelRows(ctx) or {}) do if r.state == "cancel" then advised[r.key .. "|" .. r.unit] = true end end
    for _, r in ipairs(undercut) do if advised[r.id .. "|" .. r.mine] then cancel[#cancel + 1] = r end end
    return ns.BuildNow({ deals = deals, undercut = cancel, sell = bags, craft = craft, farm = farm,
      shop = shop }, ctx), nil, busy or busyFarm or busyCraft or busyDeals or busyShop
  elseif active == "craft" then
    local items, busy = ns.CraftList()
    return items, nil, busy
  end
  if active == "deals" then
    local items, busy = ns.ShownDeals()
    return items, nil, busy
  elseif active == "shop" then
    local items, busy = Starred(ctx)
    return items, nil, busy
  elseif active == "sell" then
    local items, bags, total, busy = Bags(ctx)
    for _, r in ipairs(bags) do items[#items + 1] = r end
    return items, total, busy
  elseif active == "farm" or active == "flip" then
    local items, busy = ns.BackgroundList(active)
    return items, nil, busy
  end
  return {}
end

function ns.Refresh()
  if not frame or not frame:IsShown() then return end
  ns.RestJobs()
  UpdateBar()
  local sum = ns.Store():Summary(ns.Now())
  local ctx = ns.Context(sum)
  local notes, level = ns.HistoryNotes(sum)
  local now = ctx.now
  active = active or "now"
  if active == "flip" and not ns.Setting("advanced") then active = "deals" end

  local items, total, busy = BuildList(ctx)
  list = items

  local intro = INTRO[active]
  if active == "deals" then intro = format(intro, ctx.dealPct, ctx.cutPct)
  elseif active == "sell" then intro = format(intro, total and Money(total) or "...")
  elseif active == "flip" then intro = format(intro, ctx.cutPct) end
  local lines = {}
  if intro ~= "" then lines[1] = intro end
  if active ~= "help" and active ~= "deals" and notes[1] then lines[#lines + 1] = WARN .. notes[1] .. "|r" end
  if active == "now" and ctx.scannedAt and now - ctx.scannedAt > 3600 then
    lines[#lines + 1] = WARN .. format("Your last scan was %s. Scan again for advice you can count on.", ns.Ago(ctx.scannedAt, now)) .. "|r"
  end
  if busy then lines[#lines + 1] = DIM .. "updating prices...|r" end
  notesText:SetText(table.concat(lines, "\n"))

  tabs:Update(active, not ns.Setting("advanced") and { flip = true } or nil)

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
    elseif active == "now" then
      why = "Nothing stands out right now. Scan again later, or open your professions and fill your bags."
    elseif active == "craft" then
      why = next(ns.MyRecipes()) and "Nothing you can make is worth it at today's prices." or "Open a profession to add the recipes you know."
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
  frame.count:SetText(not help and active ~= "now" and #list > 0 and format("%d items", #list) or "")
end

local pending
function ns.RefreshSoon()
  if pending or not frame or not frame:IsShown() then return end
  pending = true
  C_Timer.After(0.4, function() pending = false ns.Refresh() end)
end

-- Something changed: refresh only if the open tab is made from it.
ns.On("changed", function(...)
  local depends = DEPENDS[active or "now"]
  for i = 1, select("#", ...) do
    if depends[select(i, ...)] then return ns.RefreshSoon() end
  end
  if (...) == "warm" and frame and frame:IsShown() then PaintRows(ns.Now()) end
end)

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

  frame.bg = K.Tex(frame, "BACKGROUND", "window")
  frame.bg:SetAllPoints()
  local head = K.Tex(frame, "BORDER", "panel")
  head:SetPoint("TOPLEFT") head:SetPoint("TOPRIGHT") head:SetHeight(72)
  K.Border(frame)

  local logo = frame:CreateTexture(nil, "ARTWORK")
  logo:SetSize(28, 28)
  logo:SetPoint("TOPLEFT", 12, -8)
  logo:SetTexture(ns.ICON)
  local title = K.Font(frame, "huge")
  title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
  title:SetText(T.NAME)
  local by = K.Font(frame, "tiny", "muted")
  by:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 1)
  by:SetText("Created by Baj")

  local close = K.Button(frame, 22, "×", "bare")
  close:SetHeight(22)
  close.closes = true
  close:SetPoint("TOPRIGHT", -8, -10)
  close:SetScript("OnClick", function() frame:Hide() end)
  headerSub = K.Font(frame, "small", "muted", "RIGHT")
  headerSub:SetPoint("RIGHT", close, "LEFT", -8, 0)

  tabs = K.Tabs(frame, TABS, function(key) active, offset = key, 0 ns.Refresh() end)
  tabs:SetPoint("TOPLEFT", 8, -44)

  frame.count = K.Font(frame, "small", "muted", "RIGHT")
  frame.count:SetPoint("TOPRIGHT", -16, -52)

  notesText = K.Font(frame, "small", "muted")
  notesText:SetPoint("TOPLEFT", 16, -82)
  notesText:SetPoint("TOPRIGHT", -16, -82)
  notesText:SetSpacing(3)
  notesText:SetHeight(44)
  notesText:SetMaxLines(3)
  notesText:SetJustifyV("TOP")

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

  view = { total = 0, visible = ROWS, offset = 0 }
  function view.ScrollTo(_, to) offset = to PaintRows(ns.Now()) end
  scrollBar = K.Scrollbar(frame, view)
  scrollBar:SetPoint("TOPLEFT", body, "TOPRIGHT", 3, 0)
  scrollBar:SetHeight(ROWS * ROW_H)

  statusLogo = body:CreateTexture(nil, "ARTWORK")
  statusLogo:SetSize(128, 128)
  statusLogo:SetPoint("TOPRIGHT", -12, -4)
  statusLogo:SetTexture(ns.LOGO)
  statusLogo:Hide()
  statusText = K.Font(body, "small")
  statusText:SetPoint("TOPLEFT", 10, -4)
  statusText:SetPoint("TOPRIGHT", -150, -4)
  statusText:SetSpacing(3)
  statusText:Hide()

  emptyText = K.Font(body, "title", "muted", "CENTER")
  emptyText:SetPoint("TOPLEFT", 40, -40)
  emptyText:SetPoint("TOPRIGHT", -40, -40)
  emptyText:SetSpacing(5)

  local foot = K.Tex(frame, "BORDER", "panel")
  foot:SetPoint("BOTTOMLEFT") foot:SetPoint("BOTTOMRIGHT") foot:SetHeight(T.space.bar)
  scanBtn = K.Button(frame, 120, "Scan", "main")
  scanBtn:SetPoint("BOTTOMLEFT", 12, 8)
  scanBtn:SetScript("OnClick", ns.StartScan)
  snipeBtn = K.Button(frame, 110, "Sniper")
  snipeBtn:SetPoint("LEFT", scanBtn, "RIGHT", 8, 0)
  snipeBtn:SetScript("OnClick", ns.ToggleSniper)
  frame.snipeInfo = K.Line(frame, "tiny", "muted")
  frame.snipeInfo:SetPoint("LEFT", snipeBtn, "RIGHT", 10, 0)
  frame.snipeInfo:SetWidth(170)
  local legend = K.Font(frame, "tiny", "muted", "RIGHT")
  legend:SetPoint("BOTTOMRIGHT", -14, 14)
  legend:SetText("Bar = next 24 h:  " .. T.Color("cheap", "blue cheap") .. "  ·  " .. T.Color("dear", "orange pricey") .. "  ·  /fh help")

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
  ns.AttachTabs()
  if ns.Setting("autoScan") then
    C_Timer.After(1, function() if ns.ahOpen and ns.scan.state == "idle" and ns.ScanCooldown() <= 0 then ns.StartScan() end end)
  end
  if ns.Setting("openWithAH") then ns.Show() else ns.Refresh() end
end
function ns.OnAHClosed()
  ns.CloseAHTab()
  ns.Refresh()
end
function ns.OnLogin() ns.UpdateMinimapButton() end

-- Item names arriving from the server: only matters if a row on screen is waiting for one.
local names = CreateFrame("Frame")
names:RegisterEvent("GET_ITEM_INFO_RECEIVED")
names:SetScript("OnEvent", function() if ns.waitingItems then ns.RefreshSoon() end end)
