-- ForeverHours: our tabs on Blizzard's auction house window. Created by Baj.
-- Our tabs show one panel of our own on top of Blizzard's window. Blizzard's functions and tables are only
-- read or hooked (hooksecurefunc), never changed, so its own tabs keep working as they are.
local _, ns = ...

local K, T = ns.UI, ns.Theme
local floor = math.floor

local TABS = {   -- key, label, setting that hides it
  { "shop", "Shopping", "tabShop" }, { "sell", "Selling", "tabSell" }, { "cancel", "Cancelling", "tabCancel" }, { "home", "ForeverHours", "tabHome" },
}
local pages = {}     -- key -> { build = fn(parent), refresh = fn(page, what), depends = {...}, open, close, tick }
local panel, buttons, header, current = nil, {}, nil, nil

-- Each tab's file adds its page here.
function ns.AddPage(key, page) pages[key] = page end

local function BlizzardTab()
  local ah = AuctionHouseFrame
  return ah and ah.Tabs and ah.selectedTab and ah.Tabs[ah.selectedTab]
end

local function PaintTabs()
  for key, b in pairs(buttons) do
    local on = key == current
    b.line:SetShown(on)
    K.Paint(b.bg, on and "hover" or "panel")
    K.TextColor(b.label, on and "text" or "muted")
  end
end

-------------------------------------------------------------------- opening and closing
function ns.CloseAHTab()
  if not current then return end
  local page = pages[current]
  current, ns.ahTab = nil, nil
  K.CloseMenu()
  if K.dialog then K.dialog:Hide() end
  if page.close then page.close(page) end
  page.frame:Hide()
  panel:Hide()
  PaintTabs()
  local tab = BlizzardTab()
  if tab and PanelTemplates_SelectTab then PanelTemplates_SelectTab(tab) end
end

local waiting = {}
function ns.RefreshAHTab(what)
  local page = current and pages[current]
  if page and panel:IsVisible() then
    ns.RestJobs()
    page.refresh(page, what or {})
  end
end
-- All changes within a moment lead to one refresh.
local function RefreshSoon(what)
  if not next(waiting) then
    C_Timer.After(0.1, function()
      local w = waiting
      waiting = {}
      ns.RefreshAHTab(w)
    end)
  end
  waiting[what] = true
end

function ns.OpenAHTab(key)
  if not panel or not pages[key] then return end
  if current == key then return end
  if current then
    local old = pages[current]
    if old.close then old.close(old) end
    old.frame:Hide()
    K.CloseMenu()
  end
  current, ns.ahTab = key, key
  local page = pages[key]
  if not page.frame then
    page.frame = CreateFrame("Frame", nil, panel)
    page.frame:SetPoint("TOPLEFT", 10, -48)
    page.frame:SetPoint("BOTTOMRIGHT", -10, 10)
    page.build(page, page.frame)
  end
  header:SetText(({ shop = "Shopping", sell = "Selling", cancel = "Cancelling", home = "Scan and settings" })[key])
  page.frame:Show()
  panel:Show()
  local tab = BlizzardTab()
  if tab and PanelTemplates_DeselectTab then PanelTemplates_DeselectTab(tab) end   -- so it can be clicked to go back
  PaintTabs()
  if page.open then page.open(page) end
  ns.RestJobs()
  page.refresh(page, { open = true })
end

-------------------------------------------------------------------- building it
local function OtherTabs()   -- another addon has added tabs after Blizzard's
  return C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Auctionator") and true or false
end

function ns.PlaceAHTabs()
  local ah = AuctionHouseFrame
  if not (panel and ah and ah.Tabs) then return end
  local shown, width = {}, 0
  for _, t in ipairs(TABS) do
    local b = buttons[t[1]]
    local show = ns.Setting(t[3])
    b:SetShown(show)
    if show then shown[#shown + 1] = b width = width + b:GetWidth() + 4 end
  end
  if current and not buttons[current]:IsShown() then ns.CloseAHTab() end
  local last = ah.Tabs[#ah.Tabs]
  local right, edge = last:GetRight(), ah:GetRight()
  -- beside Blizzard's tabs if there's room, or else in a row of their own underneath
  local below = OtherTabs() or not right or not edge or right + 8 + width > edge - 184
  for i, b in ipairs(shown) do
    b:ClearAllPoints()
    if i > 1 then b:SetPoint("LEFT", shown[i - 1], "RIGHT", 4, 0)
    elseif below then b:SetPoint("TOPLEFT", ah, "BOTTOMLEFT", 14, -32)
    else b:SetPoint("LEFT", last, "RIGHT", 8, 1) end
  end
end

local function Build(ah)
  panel = K.Box(ah, "window")
  panel:SetAllPoints(ah)
  panel:SetFrameLevel(ah:GetFrameLevel() + 600)   -- above Blizzard's border (500) and close button (510)
  panel:EnableMouse(true)
  panel:Hide()
  local head = K.Tex(panel, "BORDER", "panel")
  head:SetPoint("TOPLEFT") head:SetPoint("TOPRIGHT") head:SetHeight(38)
  local logo = panel:CreateTexture(nil, "ARTWORK")
  logo:SetSize(24, 24)
  logo:SetPoint("TOPLEFT", 10, -7)
  logo:SetTexture(ns.ICON)
  local title = K.Font(panel, "big")
  title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
  title:SetText(T.NAME)
  header = K.Font(panel, "title", "muted")
  header:SetPoint("LEFT", title, "RIGHT", 10, 0)
  local close = K.Button(panel, 22, "×", "bare")
  close:SetHeight(22)
  close.closes = true
  close:SetPoint("TOPRIGHT", -8, -8)
  close:SetScript("OnClick", function() C_AuctionHouse.CloseAuctionHouse() end)
  panel.house = K.Font(panel, "small", "muted", "RIGHT")
  panel.house:SetPoint("RIGHT", close, "LEFT", -10, 0)

  for _, t in ipairs(TABS) do
    local b = K.Button(ah, 60, t[2])
    b:SetWidth(floor(b.label:GetStringWidth()) + 26)
    b:SetHeight(26)
    b.line = K.Tex(b, "ARTWORK", "accent")
    b.line:SetHeight(2)
    b.line:SetPoint("BOTTOMLEFT") b.line:SetPoint("BOTTOMRIGHT")
    b:SetScript("OnClick", function() ns.OpenAHTab(t[1]) end)
    buttons[t[1]] = b
  end
  PaintTabs()

  -- Any of Blizzard's own tabs (or another addon's) was chosen: get out of the way.
  local left, leftAt
  hooksecurefunc(ah, "SetDisplayMode", function()
    if current then left, leftAt = current, GetTime() end
    ns.CloseAHTab()
  end)
  -- Right-clicking an item in your bags puts it in Blizzard's sell window. With our Selling tab open, pick it there.
  if ah.SetPostItem then
    hooksecurefunc(ah, "SetPostItem", function(_, loc)
      if left == "sell" and leftAt == GetTime() and loc and loc.IsValid and loc:IsValid() then
        ns.OpenAHTab("sell")
        ns.Emit("pick", loc)
      end
    end)
  end
  C_Timer.NewTicker(0.5, function()
    local page = current and pages[current]
    if page and panel:IsVisible() and page.tick then page.tick(page) end
  end)
end

function ns.AttachTabs()
  local ah = AuctionHouseFrame
  if not ah or not ah.Tabs then return end
  if not panel then Build(ah) end
  panel.house:SetText(ns.HouseName())
  ns.PlaceAHTabs()
end

ns.On("changed", function(...)
  if select("#", ...) > 0 and (...) == "settings" then ns.PlaceAHTabs() end
  local page = current and pages[current]
  if not page then return end
  for i = 1, select("#", ...) do
    local what = select(i, ...)
    if page.depends[what] then RefreshSoon(what) end
  end
end)
ns.On("listings", function(key)
  local page = current and pages[current]
  if page and page.listings then page.listings(page, key) end
end)
