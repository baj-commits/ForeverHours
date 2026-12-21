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
local under, underTitle   -- the tab (Blizzard's or another addon's) whose page lies under ours, and its title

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

-------------------------------------------------------------------- everybody else's tabs
-- Other addons put tabs on this window in different ways: in Blizzard's own list, in a frame of their own, through
-- a shared library, some a moment after the window opens. So don't ask who they are: look at what's there.
local Taken

local function IsTab(b) return b.LeftActive ~= nil or b.LeftDisabled ~= nil end   -- from Blizzard's tab templates

-- Calls fn(button, left, bottom, right, top) for every button hanging under the window that isn't ours. Positions
-- are from the window's bottom left corner, in its own size.
local function EachButton(fn)
  local ah = AuctionHouseFrame
  local x0, y0, scale = ah:GetLeft(), ah:GetBottom(), ah:GetEffectiveScale()
  if not (x0 and y0 and scale and scale > 0) then return end
  local function Look(f)
    if (f.IsForbidden and f:IsForbidden()) or f.tabKey or not f:IsVisible() or not f:IsObjectType("Button") then return end
    local l, b, w, h = f:GetRect()
    if not (l and b and w and h) then return end
    local k = f:GetEffectiveScale() / scale
    l, b, w, h = l * k - x0, b * k - y0, w * k, h * k
    if b + h / 2 < 0 and b > -200 and w > 0 then fn(f, l, b, l + w, b + h) end
  end
  for _, child in ipairs({ ah:GetChildren() }) do
    if not (child.IsForbidden and child:IsForbidden()) then
      Look(child)
      if child ~= panel then for _, inner in ipairs({ child:GetChildren() }) do Look(inner) end end
    end
  end
end

local hooked = {}
local function WatchTabs()
  EachButton(function(b)
    if hooked[b] or not IsTab(b) then return end
    hooked[b] = true
    b:HookScript("OnClick", Taken)
  end)
end

-------------------------------------------------------------------- opening and closing
-- how: nil = the page under ours is back, "blizzard" = one of Blizzard's pages was chosen, "taken" = another addon
-- is showing its page and looks after the tabs and the title itself
function ns.CloseAHTab(how)
  if not current then return end
  local page = pages[current]
  current, ns.ahTab = nil, nil
  K.CloseMenu()
  if K.dialog then K.dialog:Hide() end
  if page.close then page.close(page) end
  page.frame:Hide() page.strip:Hide()
  panel:Hide()
  PaintTabs()
  local ah, back, title = AuctionHouseFrame, under, underTitle
  under, underTitle = nil, nil
  if how == "taken" then return end
  if how == "blizzard" or not back then back = BlizzardTab() end
  if back then PanelTemplates_SelectTab(back) end
  if back == BlizzardTab() then
    if ah.UpdateTitle then ah:UpdateTitle() end
  elseif title and ah.SetTitle then ah:SetTitle(title) end
end

-- Another addon's tab was clicked. Some lay their page over Blizzard's without telling its window.
Taken = function(b)
  if current and not b:IsEnabled() then ns.CloseAHTab("taken") end   -- the chosen tab is the disabled one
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

function ns.OpenAHTab(key)   -- true if it's open now
  if not panel or not pages[key] then return false end
  if current == key then return true end
  if current then
    local old = pages[current]
    if old.close then old.close(old) end
    old.frame:Hide() old.strip:Hide()
    K.CloseMenu()
  end
  local first = not current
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
  local ah = AuctionHouseFrame
  WatchTabs()
  if first then
    under = nil
    EachButton(function(b) if IsTab(b) and not b:IsEnabled() then under = b end end)
    local text = ah.GetTitleText and ah:GetTitleText()
    underTitle = text and text:GetText()
  end
  if ah.SetTitle then ah:SetTitle(TITLES[key]) end
  for _, tab in pairs({ under or false, BlizzardTab() or false }) do
    if tab then PanelTemplates_DeselectTab(tab) end   -- so it can be clicked to go back
  end
  PaintTabs()
  if page.open then page.open(page) end
  ns.RestJobs()
  page.refresh(page, { open = true })
  return true
end

-------------------------------------------------------------------- building it
local TOP, ROW, GAP, START = 4, 32, 3, 20   -- where Blizzard's row of tabs starts, its height, and the gaps in it
local LOOKS = { { 20, 70 }, { 8, 50 }, { 0, 36 } }   -- padding and least width: as Blizzard's, then narrower

-- Ours carry on where the last tab in Blizzard's row ends, whoever made that one, a bit narrower if need be. If
-- there's still no room they go in the first free row underneath, all together.
function ns.PlaceAHTabs()
  local ah = AuctionHouseFrame
  if not (panel and ah and ah.Tabs) then return end
  local shown = {}
  for _, t in ipairs(TABS) do
    local b = buttons[t[1]]
    local show = ns.Setting(t[3])
    b:SetShown(show)
    if show then shown[#shown + 1] = b end
  end
  if current and not buttons[current]:IsShown() then ns.CloseAHTab() end
  -- some addons shrink the whole window to nothing to hide it: texts can't be measured then
  if #shown == 0 or (ah:GetEffectiveScale() or 0) < 0.1 then return end
  WatchTabs()
  local others = {}
  EachButton(function(_, l, b, r, t) others[#others + 1] = { l = l, b = b, r = r, t = t } end)
  local edge = ah:GetWidth()
  local x, top
  for row = 0, 5 do
    top = TOP - row * ROW
    x = START
    for _, o in ipairs(others) do
      if o.t > top - ROW + 4 and o.b < top - 4 then x = math.max(x, o.r + GAP) end
    end
    local fits
    for _, look in ipairs(LOOKS) do
      local width = -GAP
      for _, b in ipairs(shown) do
        PanelTemplates_TabResize(b, look[1], nil, look[2])
        width = width + b:GetWidth() + GAP
      end
      fits = x + width <= edge
      if fits then break end
    end
    if fits then break end
  end
  for i, b in ipairs(shown) do
    b:ClearAllPoints()
    if i > 1 then b:SetPoint("TOPLEFT", shown[i - 1], "TOPRIGHT", GAP, 0)
    else b:SetPoint("TOPLEFT", ah, "BOTTOMLEFT", x, top) end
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
  hooksecurefunc(ah, "SetDisplayMode", function(_, mode)
    if current then left, leftAt = current, GetTime() end
    -- a page with nothing on it: another addon is about to show its own
    ns.CloseAHTab(type(mode) == "table" and #mode == 0 and "taken" or "blizzard")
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
  for _, wait in ipairs({ 0, 0.1, 0.5, 1.5, 3 }) do   -- other addons may still be adding theirs
    C_Timer.After(wait, function() if ah:IsShown() then ns.PlaceAHTabs() end end)
  end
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
