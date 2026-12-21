-- ForeverHours: our tabs on Blizzard's auction house window. Created by Baj.
-- Our pages sit inside Blizzard's window, over its page and under its border, so its title, portrait, close button
-- and gold stay in use. Blizzard's functions and tables are only read or hooked (hooksecurefunc), never changed,
-- so its own tabs keep working as they are.
local _, ns = ...

local K = ns.UI

local TABS = {   -- key, label, setting that hides it
  { "shop", "Shopping", "tabShop" }, { "sell", "Selling", "tabSell" }, { "cancel", "Cancelling", "tabCancel" }, { "home", "ForeverHours", "tabHome" },
}
local TITLES = { shop = "ForeverHours: Shopping", sell = "ForeverHours: Selling", cancel = "ForeverHours: Cancelling", home = "ForeverHours" }
-- Our pages are 788 x 483. Blizzard's round portrait covers their top left corner: keep the first 56 pixels of
-- the top 32 free. A page also gets the strip beside your gold, at the bottom of the window (612 x 22).
-- key -> { build = fn(page, frame, strip), refresh = fn(page, what), depends = {...}, open, close, tick }
local pages = {}
local panel, buttons, current = nil, {}, nil

-- Each tab's file adds its page here.
function ns.AddPage(key, page) pages[key] = page end

local function BlizzardTab()
  local ah = AuctionHouseFrame
  return ah and ah.Tabs and ah.selectedTab and ah.Tabs[ah.selectedTab]
end

local function PaintTabs()
  for key, b in pairs(buttons) do
    if key == current then PanelTemplates_SelectTab(b) else PanelTemplates_DeselectTab(b) end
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
  page.frame:Hide() page.strip:Hide()
  panel:Hide()
  PaintTabs()
  local tab = BlizzardTab()
  if tab then PanelTemplates_SelectTab(tab) end
  if AuctionHouseFrame.UpdateTitle then AuctionHouseFrame:UpdateTitle() end   -- Blizzard's own title again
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
    old.frame:Hide() old.strip:Hide()
    K.CloseMenu()
  end
  current, ns.ahTab = key, key
  local page = pages[key]
  if not page.frame then
    page.frame = K.New("Frame", panel)
    page.frame:SetPoint("TOPLEFT", 4, -5)
    page.frame:SetPoint("BOTTOMRIGHT", -4, 1)
    page.strip = K.New("Frame", panel.strip)
    page.strip:SetPoint("TOPLEFT", 4, -1)
    page.strip:SetPoint("BOTTOMRIGHT", -4, 1)
    page.build(page, page.frame, page.strip)
  end
  page.frame:Show() page.strip:Show()
  panel:Show()
  if AuctionHouseFrame.SetTitle then AuctionHouseFrame:SetTitle(TITLES[key]) end
  local tab = BlizzardTab()
  if tab then PanelTemplates_DeselectTab(tab) end   -- so it can be clicked to go back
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
    if show then shown[#shown + 1] = b width = width + b:GetWidth() + 3 end
  end
  if current and not buttons[current]:IsShown() then ns.CloseAHTab() end
  local last = ah.Tabs[#ah.Tabs]
  local right, edge = last:GetRight(), ah:GetRight()
  -- beside Blizzard's tabs if there's room, or else in a row of their own underneath
  local below = OtherTabs() or not right or not edge or right + width > edge
  for i, b in ipairs(shown) do
    b:ClearAllPoints()
    if i > 1 then b:SetPoint("TOPLEFT", shown[i - 1], "TOPRIGHT", 3, 0)
    elseif below then b:SetPoint("TOPLEFT", ah, "BOTTOMLEFT", 20, -28)
    else b:SetPoint("TOPLEFT", last, "TOPRIGHT", 3, 0) end
  end
end

local function Build(ah)
  -- above everything on Blizzard's pages (their highest part is at 350), under its portrait (400) and border (500)
  local level = ah.PortraitContainer and ah.PortraitContainer:GetFrameLevel() - 30 or ah:GetFrameLevel() + 370
  panel = CreateFrame("Frame", nil, ah)
  panel.native = true
  panel:SetFrameLevel(level)
  panel:SetPoint("TOPLEFT", 2, -21)
  panel:SetPoint("BOTTOMRIGHT", -2, 28)
  panel:EnableMouse(true)
  panel:Hide()
  K.Native.Stone(panel, true)
  panel.strip = K.New("Frame", panel)   -- right of your gold; Blizzard's own page has a button here
  panel.strip:SetPoint("TOPLEFT", ah, "BOTTOMLEFT", 178, 28)
  panel.strip:SetPoint("BOTTOMRIGHT", ah, "BOTTOMRIGHT", -2, 4)   -- the tabs start here
  panel.strip:EnableMouse(true)
  K.Native.Stone(panel.strip)

  -- The template adds each tab to its parent's list of tabs. That must not be Blizzard's, so ours have a parent
  -- of their own.
  local holder = CreateFrame("Frame", nil, ah)
  holder:SetAllPoints()
  holder:SetFrameLevel(ah:GetFrameLevel())
  holder.tabPadding, holder.minTabWidth = 20, 70   -- as Blizzard's own on this window
  for _, t in ipairs(TABS) do
    local b = CreateFrame("Button", nil, holder, "PanelTabButtonTemplate")
    b.tabKey, b.label = t[1], b.Text
    b:SetText(t[2])
    PanelTemplates_TabResize(b, holder.tabPadding, nil, holder.minTabWidth)
    b:SetScript("OnClick", function()
      PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
      ns.OpenAHTab(t[1])
    end)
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
