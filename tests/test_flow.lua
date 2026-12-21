-- Whole visits to the auction house in the mock client, upgrades of saved data, layout geometry, and
-- proof that no click ever does more than one thing. Loaded by run.lua.
return function(T)
  local test, eq, World, Start, History = T.test, T.eq, T.World, T.Start, T.History
  local NOW = 1797940800

  local function Market(W)
    for i = 1, 30 do W:AddListing({ id = 100, qty = 20, price = 1200 + i }) end
    W:AddListing({ id = 101, qty = 50, price = 400 })
    W:AddListing({ id = 200, price = 60000 })
    W:AddListing({ id = 200, price = 99000 })
    W:AddListing({ id = 300, suffix = 14303, price = 50000 })
  end
  local function Items(ns)
    return { [100] = History(ns, 1234, { sold = 400, watched = 86400, lf = NOW - 1800, qty = 700 }), [200] = History(ns, 95000, { sold = 9, watched = 86400 }) }
  end
  local function FakeAuctionator(W, broken)
    local update
    W.G.Auctionator = { API = { v1 = {
      GetAuctionPriceByItemID = function(_, id) if broken then error("changed") end return id == 101 and 450 or nil end,
      GetAuctionAgeByItemID = function() return 0 end,
      RegisterForDBUpdate = function(_, fn) update = fn end,
    } } }
    return function() if update then update() end end
  end

  local function Visit(with)
    local W = World({ setup = Market })
    local updated = with and FakeAuctionator(W, with == "broken")
    W.bags[0][1] = { id = 100, count = 40 }
    W.bags[0][2] = { id = 101, count = 12 }
    W.bags[0][3] = { id = 200, count = 1 }
    local ns = Start(W, Items(W.ns))
    local C = W.G.C_AuctionHouse
    W:Slash("") W:Advance(1) W:Slash("")
    W:OpenAH() W:Advance(1)
    W:Hardware(ns.StartScan) W:Advance(0.6) W:CloseAH() W:Advance(3)         -- closed mid-scan
    eq(ns.scan.state, "idle", "scan state after closing")
    W:Advance(900) W:OpenAH() W:Advance(1)
    T.Scan(W)
    if updated then updated() end
    for _, tab in ipairs({ "now", "deals", "shop", "sell", "craft", "farm", "flip", "help" }) do ns.Show(tab) W:Advance(1) end
    W:Hardware(ns.SearchAH, 200) W:Advance(2)
    C.SendSearchQuery(C.MakeItemKey(200, 30, 0), {}, false) W:Advance(1)
    -- buying: your own two clicks for a commodity, one for an item
    W:Hardware(C.StartCommoditiesPurchase, 100, 5) W:Advance(1)
    W:Hardware(C.ConfirmCommoditiesPurchase, 100, 5) W:Advance(1)
    for _, l in ipairs(W.ah.listings) do
      if l.id == 200 and not l.sold then W:Hardware(C.PlaceBid, l.auctionID or l.id, l.price) break end
    end
    W:Advance(1)
    -- posting with Blizzard's own window, helped by ours
    T.PutOnSale(W, 0, 1)
    local use = T.FindText(W, W.G.AuctionHouseFrame, "Use")
    W:Click(use:GetParent())
    W:Click(W.G.AuctionHouseFrame.CommoditiesSellFrame.PostButton)
    W:Advance(2)
    C.QueryOwnedAuctions({}) W:Advance(1)
    eq(#ns.mine, 1, "your auction is seen")
    -- cancelling
    local own = C.GetOwnedAuctionInfo(1)
    W:Hardware(C.CancelAuction, own.auctionID) W:Advance(1)
    C.QueryOwnedAuctions({}) W:Advance(1)
    eq(#ns.mine, 0, "and its cancelling")
    W:CloseAH() W:Advance(1)
    W:Check()
    return W
  end

  test("a whole visit: scan, close mid-scan, search, buy, post, cancel", function() Visit(false) end)
  test("the same with Auctionator installed", function() Visit(true) end)
  test("the same with an Auctionator whose API breaks", function() Visit("broken") end)

  test("/reload keeps everything", function()
    local W = Visit(false)
    local db = W:Logout()
    local W2 = World({ now = W.now, setup = Market })
    W2:Login(db) W2:Advance(1)
    local a, b = W.ns.Store():Stats(100, W.now), W2.ns.Store():Stats(100, W.now)
    eq(b.base, a.base) eq(b.turn, a.turn) eq(b.nobs, a.nobs)
    W2:Slash("") W2:Advance(1)
    W2:Check()
  end)

  test("logging out in the middle of saving a scan still saves it", function()
    local W = World({ setup = Market })
    local ns = Start(W, Items(W.ns))
    W:OpenAH() W:Advance(1)
    ns.FRAME_MS = 0   -- one item per frame, so it is caught half way
    W:Hardware(ns.StartScan)
    for _ = 1, 5000 do W:Advance(1 / 60) if ns.scan.state == "saving" then break end end
    eq(ns.scan.state, "saving")
    W:CloseAH()
    local db = W:Logout()
    W:Check()
    eq(#T.House(W).fullScans, 1, "scan recorded")
    assert(db.houses["US-Normal-Horde"].items[101], "cloth saved")
  end)

  test("a Blackwater scan is saved under Blackwater even if you leave while it's saving", function()
    local W = World({ setup = Market })
    local ns = Start(W, Items(W.ns))
    W:OpenAH(true) W:Advance(1)
    eq(ns.HouseKey(), "US-Normal-Blackwater")
    ns.FRAME_MS = 0
    W:Hardware(ns.StartScan)
    for _ = 1, 5000 do W:Advance(1 / 60) if ns.scan.state == "saving" then break end end
    W:CloseAH() W:Advance(5)
    eq(ns.HouseKey(), "US-Normal-Horde")
    local db = W.G.ForeverHoursDB
    assert(db.houses["US-Normal-Blackwater"].items[101], "cloth under Blackwater")
    eq(#db.houses["US-Normal-Horde"].fullScans, 0, "nothing under Horde")
    eq(db.houses["US-Normal-Horde"].items[101], nil)
    W:Check()
  end)

  ------------------------------------------------------------------ upgrading
  test("data saved by the real 1.2.3 carries over", function()
    local old = dofile(T.here .. "fixture_1_2_3.lua")
    local W = World()
    W:Login(old) W:Advance(1)
    local db = W.G.ForeverHoursDB
    eq(db.version, 5) eq(db.watch[100], true) eq(db.settings.dealPct, 12) eq(db.settings.minPrice, 500) eq(db.minimap.angle, 200)
    local st = W.ns.Store()
    local s = st:Stats(100, W.now)
    assert(s.base > 1000 and s.base < 1310, "ore price kept")
    eq(#st.house.fullScans, 24)
    -- 1.2.3 lumped both suffixes into item 300: kept, but not used as a price
    assert(st.house.items[300], "nothing deleted") eq(st:Stats(300, W.now), nil)
    assert(st:Stats("300:14303", W.now).base > 50000, "browsed suffix price kept")
    for _, tab in ipairs({ "now", "deals", "shop", "sell", "craft", "farm", "help" }) do W.ns.Show(tab) W:Advance(1) end
    W:Check()
  end)

  test("1.2.3's mixed gear record isn't counted as sold by the next scan", function()
    local W = World()
    local ns = W.ns
    local r = ns.Decode(History(ns, 2200, { sold = 5, watched = 7200, qty = 2, lf = NOW - 1800 }))
    r.fq = 2
    local W2 = Start(W, { [300] = ns.Encode(r), ["300:14303"] = History(ns, 50000) }, { version = 3 })
    W2.Store().house.fullScans[1] = NOW - 1800
    W:AddListing({ id = 300, suffix = 14303, price = 50000 })
    W:OpenAH() W:Advance(1)
    T.Scan(W)
    eq(ns.Store():Head(300).d, 5)
  end)

  test("records kept under an unknown suffix move over when the suffix is learned", function()
    local W = World()
    local ns = Start(W, { ["300:b12718"] = History(W.ns, 50000, { days = 5 }), ["300:14303"] = History(W.ns, 52000, { days = 9, lt = NOW - 9000 }) },
      { watch = { ["300:b12718"] = true } })
    W.bags[0][1] = { id = 300, suffix = 14303, count = 1 }
    W:OpenAH() W:Advance(1)
    ns.Show("sell") W:Advance(1)
    eq(ns.BagItems()[1].id, "300:14303")
    eq(T.House(W).items["300:b12718"], nil) eq(ns.Store():Stats("300:14303", W.now).min, 50000, "newest price")
    eq(ns.Store():Stats("300:14303", W.now).days, 10, "both histories (9 days back touches 10 dates)")
    eq(W.G.ForeverHoursDB.watch["300:14303"], true, "star moved")
    W:Check()
  end)

  ------------------------------------------------------------------ one click, one action
  -- Clicks every button this addon ever shows, on every tab, and counts what the server was asked to do.
  test("no button posts, buys or cancels more than one thing per click", function()
    local W = World({ setup = Market })
    W.bags[0][1] = { id = 100, count = 40 }
    W.bags[0][3] = { id = 200, count = 1 }
    local ns = Start(W, Items(W.ns), { settings = { advanced = true } })
    W:OpenAH() W:Advance(1)
    T.Scan(W)
    local clicks = 0
    local function ClickAll(root)
      local buttons = {}
      local function walk(f)
        if not f.__children or not f.__shown then return end
        if f.__type == "Button" and f.__scripts and f.__scripts.OnClick and not f.closes
          and f ~= W.G.AuctionHouseFrame.CommoditiesSellFrame.PostButton then buttons[#buttons + 1] = f end
        for _, c in ipairs(f.__children) do walk(c) end
      end
      walk(root)
      for _, b in ipairs(buttons) do
        for _, which in ipairs({ "LeftButton", "RightButton" }) do
          if b:IsVisible() and b:IsEnabled() then
            local before = #(W.ah.calls or {})
            W:Click(b, which)
            local n = #(W.ah.calls or {}) - before
            assert(n <= 1, "one click made " .. n .. " calls")
            local after = #(W.ah.calls or {})
            W:Advance(0.5)
            eq(#(W.ah.calls or {}), after, "calls made after the click, by a timer")
            clicks = clicks + 1
          end
        end
      end
    end
    for _, tab in ipairs({ "now", "deals", "shop", "sell", "craft", "farm", "flip", "help" }) do
      ns.Show(tab) W:Advance(0.6)
      ClickAll(W.G.ForeverHoursFrame)
    end
    ns.Show("deals")
    T.PutOnSale(W, 0, 1)
    ClickAll(W.G.AuctionHouseFrame.CommoditiesSellFrame)
    W:Check()
    assert(clicks > 60, "only " .. clicks .. " clicks tried")
  end)

  test("nothing restricted ever runs without a click, even with the sniper on for ten minutes", function()
    local W = World({ setup = Market })
    local ns = Start(W, Items(W.ns))
    W:OpenAH() W:Advance(21)
    W:Hardware(ns.ToggleSniper)
    W:Advance(600, 0.1)
    eq(#(W.ah.calls or {}), 0)
    eq(ns.sniper.active, true) assert(ns.sniper.current, "it did search")
    W:Check()
  end)

  ------------------------------------------------------------------ deals after a cheaper resale price
  test("a listing you stop short of buying becomes the price to beat", function()
    local W = World()
    local ns = W.ns
    local s = { base = 10000, low = 10000, usual = 10000, turn = 20, qty = 4, nobs = 30, conf = 1, hours = {}, noise = 0 }
    local ctx = { now = NOW, dealPct = 5, cutPct = 5, minPrice = 100, minTurn = 0.5 }
    local list = { { 7000, 1 }, { 9000, 1 }, { 9100, 1 }, { 20000, 1 } }
    local copy = {} for i, u in ipairs(list) do copy[i] = u end
    local d = ns.DealFor(1, copy, s, ctx, 0, "test", NOW, list)
    -- at 9,999 it would pay to buy the 9,000 one; competing with the 9,100 one it doesn't, so 9,000 stays
    -- listed and is the one to undercut
    eq(d.qty, 1) eq(d.post, 8999)
  end)

  ------------------------------------------------------------------ minimap button
  for _, scale in ipairs({ 0.64, 1.0, 1.15 }) do
    for _, shape in ipairs({ "ROUND", "SQUARE" }) do
      test(("minimap icon is centred in the ring's hole, on the edge (%s map, UI scale %.2f)"):format(shape:lower(), scale), function()
        local W = World({ uiScale = scale })
        W.G.GetMinimapShape = function() return shape end
        local ns = Start(W)
        local b = ns.minimapButton
        local il, ib, ir, it = W:Rect(b.icon)
        local rl, _, _, rt = W:Rect(b.ring)
        local bl, bb, br, bt = W:Rect(b)
        local px = (br - bl) / 31                                  -- screen pixels per unit
        local ringSize = 53 * px
        local hx, hy = rl + ringSize * 19.2 / 64, rt - ringSize * 18.3 / 64   -- measured hole centre
        local ix, iy = (il + ir) / 2, (ib + it) / 2
        assert(math.abs(ix - hx) < 0.01 and math.abs(iy - hy) < 0.01, ("icon off by %.3f, %.3f px"):format(ix - hx, iy - hy))
        assert(math.abs(ix - (bl + br) / 2) < 0.01 and math.abs(iy - (bb + bt) / 2) < 0.01, "click area centred too")
        assert(ir - il > ringSize * 22 / 64, "the icon fills the hole")
        local ml, mb, mr, mt = W:Rect(W.Minimap)
        for angle = 0, 345, 15 do
          W.G.ForeverHoursDB.minimap.angle = angle
          b.Position()
          local l, bo, r, t = W:Rect(b)
          local dx, dy = ((l + r) - (ml + mr)) / 2 / px, ((bo + t) - (mb + mt)) / 2 / px
          local out = shape == "ROUND" and math.sqrt(dx * dx + dy * dy) or math.max(math.abs(dx), math.abs(dy))
          assert(math.abs(out - (99 + 5)) < 0.01, ("at %d degrees it sits %.2f from the centre"):format(angle, out))
        end
        W:Check()
      end)
    end
  end
end
