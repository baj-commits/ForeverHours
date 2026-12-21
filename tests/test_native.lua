-- Our pages inside Blizzard's auction house window, in its own style, and nothing opening by itself.
-- Loaded by run.lua.
return function(T)
  local test, eq, World, Start, History = T.test, T.eq, T.World, T.Start, T.History

  -- others(W, ah): other addons adding their tabs just after the window opens
  local function Open(saved, others)
    local W = World({ setup = function(W) W:AddListing({ id = 100, qty = 20, price = 1000 }) end })
    Start(W, { [100] = History(W.ns, 1234) }, saved)
    W:OpenAH()
    if others then others(W, W.G.AuctionHouseFrame) end
    W:Advance(5)
    return W, W.ns, W.G.AuctionHouseFrame
  end
  local function WindowShown(W) local f = W.G.ForeverHoursFrame return f ~= nil and f:IsShown() end

  test("opening the auction house opens nothing of ours", function()
    local W, ns, ah = Open()
    eq(WindowShown(W), false) eq(ns.ahTab, nil) eq(ah.selectedTab, 1)
    W:CloseAH() W:Advance(1) W:OpenAH() W:Advance(3) eq(WindowShown(W), false, "nor the second time")
    ns.Show() eq(WindowShown(W), true, "/fh still opens it") W:Check()
  end)
  test("a saved setting from before doesn't make it pop up either", function()
    local W = Open({ version = 5, settings = { openWithAH = true, dealPct = 12 } })
    eq(WindowShown(W), false) eq(W.G.ForeverHoursDB.settings.dealPct, 12, "other settings stay")
  end)
  test("it can still be switched on, and stays on", function()
    local W, ns = Open()
    W:Slash("autoopen") eq(ns.Setting("openWithAH"), true)
    W:CloseAH() W:Advance(1) W:OpenAH() W:Advance(1) eq(WindowShown(W), true)
    local db = ns.OpenDB(W:Logout()) eq(db.settings.openWithAH, true, "after logging in again too")
  end)

  -------------------------------------------------------------------- inside Blizzard's window
  local PAGES = { "shop", "sell", "cancel", "home" }

  test("our pages stay inside Blizzard's border, clear of its portrait, title and gold", function()
    local W, ns, ah = Open()
    local L, B, R, Top = W:Rect(ah)
    local _, pb, pr = W:Rect(ah.PortraitContainer)
    local _, _, gr, gt = W:Rect(ah.MoneyFrameBorder)
    for _, key in ipairs(PAGES) do
      ns.OpenAHTab(key) W:Advance(1)
      local seen = 0
      for _, d in ipairs(W:DrawList(ah)) do
        local f, p = d.f, d.f:GetParent()
        local tab = false
        local q = p
        while q do if q.tabKey or q.displayMode and q ~= ah then tab = true end q = q:GetParent() end
        local level = (f.__children and f or p):GetFrameLevel()
        if not tab and level >= 370 and level < 400 then   -- ours
          seen = seen + 1
          local what = key .. ": " .. tostring(f.__text or f.__art or f.__atlas or f.__file or f.__type)
          assert(d.l >= L + 1 and d.r <= R - 1 and d.b >= B + 1 and d.t <= Top - 20, what .. " sticks out")
          assert(d.l >= gr or d.b >= gt, what .. " covers your gold")
          if p.native and f.__file ~= "Interface\\FrameGeneral\\UI-Background-Rock" and f.__atlas ~= "_UI-Frame-TopTileStreaks" and p:GetParent() ~= ah then
            assert(d.l >= pr or d.t <= pb, what .. " is under the portrait")
          end
        end
      end
      assert(seen > 15, key .. ": only " .. seen .. " things drawn")
    end
    W:Check()
  end)

  test("our pages cover all of Blizzard's page, and stay under its border and dialogs", function()
    local W, ns, ah = Open()
    ns.OpenAHTab("shop") W:Advance(1)
    local panel for _, c in ipairs(ah.__children) do if c.native then panel = c end end
    local l, b, r, t = W:Rect(panel) local L, B, R, Top = W:Rect(ah)
    eq(l - L, 2) eq(R - r, 2) eq(b - B, 28) eq(Top - t, 21)
    assert(panel:GetFrameLevel() > 350 and panel:GetFrameLevel() < ah.PortraitContainer:GetFrameLevel())
    local sl, sb, sr, st = W:Rect(panel.strip) eq(st, b) eq(sb - B, 4) eq(sr, r) assert(sl > select(3, W:Rect(ah.MoneyFrameBorder)))
  end)

  test("Blizzard's list of tabs stays its own, and its title comes back", function()
    local W, ns, ah = Open()
    eq(#ah.Tabs, 3) eq(ah.numTabs, 3)
    ns.OpenAHTab("sell") eq(ah.title, "ForeverHours: Selling") eq(ah.selectedTab, 1)
    ns.CloseAHTab() eq(ah.title, "Browse Auctions") eq(ah.BuyTab.selected, true)
    W:Check()
  end)

  test("everything on our pages has Blizzard's look; the separate window keeps ours", function()
    local W, ns, ah = Open()
    local dark = {}   -- fills in our own dark colours
    for _, n in ipairs({ "window", "panel", "input", "hover", "stripe", "selected" }) do dark[table.concat({ ns.Theme.RGB(n) }, ",")] = n end
    local function Dark(root)
      local n, which = 0, nil
      for _, d in ipairs(W:DrawList(root)) do
        local c = d.f.__color
        if c and dark[table.concat({ c[1], c[2], c[3] }, ",")] then n, which = n + 1, dark[table.concat({ c[1], c[2], c[3] }, ",")] end
      end
      return n, which
    end
    for _, key in ipairs(PAGES) do
      ns.OpenAHTab(key) W:Advance(1)
      local n, which = Dark(ah) eq(n, 0, key .. " still uses our " .. tostring(which))
    end
    ns.Show("deals") assert(Dark(W.G.ForeverHoursFrame) >= 5, Dark(W.G.ForeverHoursFrame))
    for _, d in ipairs(W:DrawList(W.G.ForeverHoursFrame)) do assert(not d.f.__art and not d.f.__atlas, "Blizzard's art in our own window") end
  end)

  test("nothing of ours hangs under the auction house except the tabs", function()
    local W, _, ah = Open()
    local _, B = W:Rect(ah)
    for _, d in ipairs(W:DrawList(ah)) do
      local q, tab = d.f:GetParent(), false
      while q do if q.tabKey or q.displayMode and q ~= ah then tab = true end q = q:GetParent() end
      assert(tab or d.b >= B - 1, "something hangs under the window: " .. tostring(d.f.__text or d.f.__type))
    end
  end)

  test("the ForeverHours tab opens and closes the separate window", function()
    local W, ns, ah = Open()
    ns.OpenAHTab("home") W:Advance(1)
    local b = T.FindText(W, ah, "Open the ForeverHours window"):GetParent()
    W:Click(b) eq(WindowShown(W), true) W:Click(b) eq(WindowShown(W), false)
    W:Check()
  end)

  -------------------------------------------------------------------- beside other addons' tabs
  local function NewTab(W, parent, after, text, x)
    local G = W.G
    local t = G.CreateFrame("Button", nil, parent, "PanelTabButtonTemplate")
    t:SetText(text)
    G.PanelTemplates_TabResize(t, 20, nil, 70) G.PanelTemplates_DeselectTab(t)
    t:SetPoint("TOPLEFT", after, "TOPRIGHT", x or 3, 0)
    t.page = G.CreateFrame("Frame", nil, G.AuctionHouseFrame)
    t.page:SetAllPoints() t.page:Hide()
    return t
  end
  -- The ways other addons do it. One lays its page over Blizzard's and never tells Blizzard's window ("quiet").
  -- The others switch Blizzard's window to a page with nothing on it.
  local function Addon(W, ah, names, kind)
    local G, tabs = W.G, {}
    local root = ah
    if kind ~= "listed" then root = G.CreateFrame("Frame", nil, ah) root:SetSize(10, 10) root:SetPoint("TOPLEFT", ah.AuctionsTab, "TOPRIGHT") end
    local last = ah.Tabs[#ah.Tabs]
    for i, name in ipairs(names) do
      local t = NewTab(W, root, i > 1 and tabs[i - 1] or last, name)
      tabs[i] = t
      t:SetScript("OnClick", function()
        if kind ~= "quiet" then ah:SetDisplayMode({}) end
        for _, b in ipairs(ah.Tabs) do G.PanelTemplates_DeselectTab(b) end
        for _, b in ipairs(tabs) do G.PanelTemplates_DeselectTab(b) b.page:SetShown(b == t) end
        G.PanelTemplates_SelectTab(t)
        ah:SetTitle(name)
      end)
    end
    G.hooksecurefunc(ah, "SetDisplayMode", function(_, mode)
      if #mode > 0 then for _, b in ipairs(tabs) do b.page:Hide() G.PanelTemplates_DeselectTab(b) end end
    end)
    return tabs
  end
  local function Ours(W, ah)
    local list = {}
    local function Look(f) for _, c in ipairs(f.__children or {}) do if c.tabKey and c:IsVisible() then list[#list + 1] = c end Look(c) end end
    Look(ah)
    return list
  end
  -- no two tabs on top of each other; returns how many rows ours use and whether they share Blizzard's row
  local function CheckRow(W, ah, theirs)
    local all = {}
    for _, t in ipairs(ah.Tabs) do all[t] = true end
    for _, t in ipairs(theirs) do all[t] = true end
    local ours = Ours(W, ah)
    for _, t in ipairs(ours) do all[t] = true end
    for a in pairs(all) do
      for b in pairs(all) do
        local al, ab, ar, at = W:Rect(a) local bl, bb, br, bt = W:Rect(b)
        if a ~= b and al < br - 0.5 and bl < ar - 0.5 and ab < bt - 1 and bb < at - 1 then
          error(a.Text:GetText() .. " and " .. b.Text:GetText() .. " are on top of each other")
        end
      end
    end
    local _, _, right = W:Rect(ah)
    local tops, rows = {}, 0
    for _, t in ipairs(ours) do
      local _, _, r, top = W:Rect(t)
      assert(r <= right + 0.5, "past the window's edge")
      if not tops[top] then tops[top] = true rows = rows + 1 end
    end
    local _, _, _, top = W:Rect(ah.BuyTab)
    return rows, tops[top] == true, #ours
  end

  for _, kind in ipairs({ "quiet", "library", "listed" }) do
    test("our tabs carry on in the same row after another addon's (" .. kind .. ")", function()
      local theirs
      local W, _, ah = Open(nil, function(W, ah) theirs = Addon(W, ah, { "Upgrades", "Alts" }, kind) end)
      local rows, same, n = CheckRow(W, ah, theirs)
      eq(n, 4) eq(rows, 1) eq(same, true, "beside, not underneath")
      W:CloseAH() W:Advance(1) W:OpenAH() W:Advance(5)
      rows, same = CheckRow(W, ah, theirs) eq(rows, 1) eq(same, true, "the second time too")
      W:Check()
    end)

    test("changing between our tabs and another addon's (" .. kind .. ")", function()
      local theirs
      local W, ns, ah = Open(nil, function(W, ah) theirs = Addon(W, ah, { "Upgrades", "Alts" }, kind) end)
      local one, two = theirs[1], theirs[2]
      local function Selected(want)
        local list = {}
        for _, l in ipairs({ ah.Tabs, theirs, Ours(W, ah) }) do for _, t in ipairs(l) do if t.selected then list[t.Text:GetText()] = true end end end
        local n = 0 for k in pairs(list) do n = n + 1 eq(k, want) end
        eq(n, 1, "one tab selected")
      end
      local function Our(key) for _, t in ipairs(Ours(W, ah)) do if t.tabKey == key then return t end end end
      W:Click(Our("sell")) eq(ns.ahTab, "sell") Selected("Selling")
      W:Click(one) eq(ns.ahTab, nil, "ours makes way") eq(one.page:IsVisible(), true) eq(ah.title, "Upgrades") Selected("Upgrades")
      W:Click(Our("shop")) eq(ns.ahTab, "shop") eq(ah.title, "ForeverHours: Shopping") Selected("Shopping")
      eq(W:Click(one), true, "can be clicked to go straight back") eq(ns.ahTab, nil) Selected("Upgrades")
      W:Click(Our("cancel")) W:Click(two) eq(ns.ahTab, nil) Selected("Alts")
      W:Click(Our("home")) W:Click(ah.BuyTab) eq(ns.ahTab, nil) eq(ah.title, "Browse Auctions") Selected("Buy")
      -- ours hidden in the settings while it lies over theirs: theirs is back
      W:Click(one) W:Click(Our("sell"))
      W.G.ForeverHoursDB.settings.tabSell = false ns.Changed("settings") W:Advance(0.5)
      eq(ns.ahTab, nil) Selected("Upgrades") eq(ah.title, "Upgrades")
      W:Check()
    end)
  end

  test("two other addons, a third that comes late, and too many to fit", function()
    local theirs, late
    local W, ns, ah = Open(nil, function(W, ah)
      theirs = Addon(W, ah, { "Upgrades", "Alts" }, "quiet")
      W.G.C_Timer.After(0.3, function() late = NewTab(W, theirs[2]:GetParent(), theirs[2], "OFA") theirs[3] = late end)
    end)
    local rows, same = CheckRow(W, ah, theirs)
    assert(late) eq(rows, 1) eq(same, true, "narrower tabs, but still the same row")
    for i, name in ipairs({ "Shopping", "Selling", "Cancelling", "Auctionator" }) do theirs[3 + i] = NewTab(W, ah.Tabs[1]:GetParent() and theirs[2]:GetParent(), theirs[2 + i], name) end
    ns.Changed("settings") W:Advance(0.5)
    rows, same = CheckRow(W, ah, theirs) eq(rows, 1, "all together") eq(same, false, "underneath when there's no room")
    W:Check()
  end)

  test("tabs are placed right however the window is scaled", function()
    local theirs
    local W, _, ah = Open(nil, function(W, ah) ah:SetScale(0.8) theirs = Addon(W, ah, { "Upgrades" }, "library") end)
    local rows, same = CheckRow(W, ah, theirs) eq(rows, 1) eq(same, true)
    W:Check()
  end)

  -- Blizzard's right-click in your bags reads which page the auction house shows. If an addon has set it, the game
  -- blocks using items until /reload.
  test("Find never switches Blizzard's page", function()
    local W, ns, ah = Open()
    local set = 0
    local real = ah.SetDisplayMode
    W:Click(ah.SellTab)
    ah.SetDisplayMode = function(self, mode) if self.displayMode ~= mode then set = set + 1 end return real(self, mode) end
    W:Hardware(ns.SearchAH, 100) W:Advance(2)
    eq(set, 0) eq(ns.ahTab, "shop", "it searches on our Shopping tab") eq(#ns.search.rows, 1)
    -- without our Shopping tab: Blizzard's own search, which only works on its Buy page
    W.G.ForeverHoursDB.settings.tabShop = false ns.Changed("settings") W:Advance(0.5)
    local n = W.ah.sent
    W:Hardware(ns.SearchAH, 100) W:Advance(1) eq(set, 0) eq(W.ah.sent, n, "on another page it only fills in the name")
    W:Click(ah.BuyTab) set = 0
    W:Hardware(ns.SearchAH, 100) W:Advance(1) eq(set, 0) eq(W.ah.sent, n + 1)
    W:Check()
  end)

  test("under a short list: small charts for more items, never one giant one", function()
    local W, ns = Open()
    for n = 1, 8 do
      ns.ShownDeals = function()
        local out = {}
        for i = 1, n do out[i] = { id = 100 + i, ts = ns.Now(), profit = 100, qty = 1, buy = 100, sell = 300, price = 100, pct = 50 } end
        return out
      end
      ns.Show("deals") ns.Refresh() W:Advance(0.5)
      local charts, count = {}, 0
      for _, d in ipairs(W:DrawList(W.G.ForeverHoursFrame)) do local p = d.f:GetParent() if rawget(p, "Draw") then charts[p] = true end end
      for c in pairs(charts) do count = count + 1 assert(c:GetHeight() <= 100 and c:GetHeight() >= 36, "height " .. c:GetHeight()) end
      eq(count, n > 6 and 0 or math.min(n, math.ceil((8 - n) / 3)), n .. " items")
    end
    W:Check()
  end)
end
