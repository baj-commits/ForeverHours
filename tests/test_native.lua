-- Our pages inside Blizzard's auction house window, in its own style, and nothing opening by itself.
-- Loaded by run.lua.
return function(T)
  local test, eq, World, Start, History = T.test, T.eq, T.World, T.Start, T.History

  local function Open(saved)
    local W = World({ setup = function(W) W:AddListing({ id = 100, qty = 20, price = 1000 }) end })
    Start(W, { [100] = History(W.ns, 1234) }, saved)
    W:OpenAH() W:Advance(3)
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
end
