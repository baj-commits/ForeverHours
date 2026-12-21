-- Bugs found by an independent review of 1.3.0. Loaded by run.lua.
return function(T)
  local test, eq, World, Start, History, Scan, House = T.test, T.eq, T.World, T.Start, T.History, T.Scan, T.House
  local EAGLE, MONKEY, B = 14303, 14305, "300:b12718"
  local SOLD = { sold = 40, watched = 86400 }
  local Strip = T.Mock.Strip
  local function Browse(W, text) W.G.C_AuctionHouse.SendBrowseQuery({ searchString = text or "Iron", sorts = {}, filters = {} }) W:Advance(1) end
  local function Search(W, id, level) W.G.C_AuctionHouse.SendSearchQuery({ itemID = id, itemLevel = level or 30, itemSuffix = 0 }, {}, false) W:Advance(1) end

  test("a suffix learned while a scan is being read doesn't split the item or invent sales", function()
    local W = World()
    for i = 1, 200 do W:AddListing({ id = 300, suffix = EAGLE, price = i == 200 and 20000 or 60000 }) end
    local ns = Start(W)
    W:OpenAH() W:Advance(1)
    Scan(W)
    W.G.ForeverHoursDB.suffixes = {}
    W:Advance(1800)
    ns.FRAME_MS = 0
    W:Hardware(ns.StartScan)
    local learned
    for _ = 1, 20000 do
      W:Advance(1 / 60)
      if not learned and ns.scan.state == "reading" and ns.scan.done >= 97 then
        learned = true
        ns.LearnSuffix(W:Link(300, EAGLE), { itemID = 300, itemSuffix = EAGLE })
      end
      if ns.scan.state == "idle" then break end
    end
    W:Advance(5)
    local r = ns.Store():Peek("300:14303")
    eq(r.fq, 200, "units") eq(r.lm, 20000, "lowest") eq(r.d, 0, "sold") eq(House(W).items[B], nil)
    W:Check()
  end)

  test("moving history to a learned suffix carries on after logging out half way", function()
    local W = World()
    local ns = Start(W, { [B] = History(W.ns, 50000) })
    ns.FRAME_MS = 0
    W.bags[0][1] = { id = 300, suffix = EAGLE, count = 1 }
    W.ah.open = true
    ns.BagItems()
    local db = W:Logout()
    local W2 = World()
    W2:Login(db) W2:Advance(5)
    eq(House(W2).items[B], nil) eq(W2.ns.Store():Stats("300:14303", W2.now) ~= nil, true)
  end)

  test("a browse that shows a normal price removes the old deal", function()
    local W = World()
    local ns = Start(W, { [200] = History(W.ns, 90000, SOLD) })
    W:AddListing({ id = 200, price = 30000 }) W:AddListing({ id = 200, price = 95000 })
    W:OpenAH() W:Advance(1) Browse(W)
    eq(ns.deals[200].price, 30000)
    table.remove(W.ah.listings, 1)
    W:Advance(60) Browse(W)
    eq(ns.deals[200], nil)
  end)

  test("an item missing from a full scan, or from its own search, isn't still for sale", function()
    for _, how in ipairs({ "scan", "search" }) do
      local W = World()
      local ns = Start(W, { [200] = History(W.ns, 90000, SOLD) }, { watch = { [200] = true } })
      W:AddListing({ id = 200, price = 30000 }) W:AddListing({ id = 100, price = 1300, qty = 5 })
      W:OpenAH() W:Advance(1) Browse(W)
      eq(ns.live[200].price, 30000)
      table.remove(W.ah.listings, 1)
      W:Advance(60)
      if how == "scan" then Scan(W) else Search(W, 200) end
      eq(ns.deals[200], nil, how .. " deal") eq(ns.live[200], nil, how .. " live")
      local shop = ns.BuildShop({ [200] = true }, ns.GetStats(), ns.Context())[1]
      eq(shop.nowPrice, nil, how .. " price now") eq(shop.cheapNow, nil, how .. " cheap now")
    end
  end)

  test("a newer browse price beats an older list of listings", function()
    local W = World()
    local ns = Start(W, { [200] = History(W.ns, 90000, SOLD) })
    W:AddListing({ id = 200, price = 80000 }) W:AddListing({ id = 200, price = 105000 })
    W:OpenAH() W:Advance(1) Scan(W)
    table.remove(W.ah.listings, 1)
    W:Advance(2400) Browse(W)
    eq(ns.BuildSell({ { id = 200, count = 1, vendor = 10000 } }, ns.GetStats(), ns.Context())[1].post, 104999)
    eq(#ns.BuildUndercut({ { key = 200, unit = 104000, qty = 1 } }, ns.GetStats(), ns.Context()), 0, "false undercut alert")
    eq(#ns.ladder[200], 2, "the scan's own list is untouched: the next scan compares against it")
  end)

  local function Helper(W)
    local out = {}
    for _, d in ipairs(W:DrawList(W.G.AuctionHouseFrame)) do
      if d.f.__type == "FontString" then
        local t = Strip(d.f:GetText())
        if t:find("Post at") or t:find("no prices") or t:find("you keep") then out[#out + 1] = t end
      end
    end
    return table.concat(out, " | ")
  end

  test("the sell helper knows a suffix it meets for the first time", function()
    local W = World()
    Start(W, { ["300:14303"] = History(W.ns, 50000, SOLD) }, { settings = { openWithAH = false } })
    W:AddListing({ id = 300, suffix = EAGLE, price = 48000 })
    W.bags[0][1] = { id = 300, suffix = EAGLE, count = 1 }
    W:OpenAH() W:Advance(1)
    T.PutOnSale(W, 0, 1) W:Advance(5)
    eq(Helper(W):find("Post at 4g 79s 99c", 1, true) ~= nil, true, Helper(W))
  end)

  test("a sold-out suffix is noticed when the sell window searches all of them at once", function()
    local W = World()
    local ns = Start(W, { ["300:14303"] = History(W.ns, 50000, SOLD) }, { suffixes = { [12718] = EAGLE, [12721] = MONKEY } })
    W:AddListing({ id = 300, suffix = EAGLE, price = 44000 }) W:AddListing({ id = 300, suffix = MONKEY, price = 9000 })
    W:OpenAH() W:Advance(1)
    local function q() W.G.C_AuctionHouse.SendSellSearchQuery({ itemID = 300, itemLevel = 0, itemSuffix = 0 }, {}, false) W:Advance(1) end
    q() eq(ns.LadderFor("300:14303")[1][1], 44000)
    table.remove(W.ah.listings, 1) W:Advance(300) q()
    eq(#ns.LadderFor("300:14303"), 0) eq(ns.live["300:14303"], nil) eq(ns.LadderFor("300:14305")[1][1], 9000)
  end)

  test("a scan row without a link can't bring back a pre-1.3.0 mix; stars on such gear carry over", function()
    local W = World()
    W:Login({ version = 3, settings = {}, watch = { [300] = true }, alts = {}, rulesOverride = {}, houses = { ["US-Normal-Horde"] = {
      items = { [300] = History(W.ns, 7000), ["300:14303"] = History(W.ns, 50000) }, fullScans = {}, hours = {}, names = {} } } })
    W:Advance(1)
    local ns, watch = W.ns, W.G.ForeverHoursDB.watch
    eq(watch["300:14303"], true, "star moved to the variant") eq(watch[300], nil)
    W:AddListing({ id = 300, suffix = EAGLE, price = 50000 }) W:AddListing({ id = 300, suffix = MONKEY, price = 3000 })
    local C = W.G.C_AuctionHouse
    local real = C.GetReplicateItemLink
    C.GetReplicateItemLink = function(i) if i == 1 then return nil end return real(i) end
    W:OpenAH() W:Advance(1) Scan(W)
    eq(House(W).mixed[300], true) eq(ns.Store():Stats(300, W.now), nil)
  end)

  test("a star on gear only full scans had seen moves to the suffixes the next scan finds", function()
    local W = World()
    W:Login({ version = 3, settings = {}, watch = { [300] = true, [200] = true }, alts = {}, rulesOverride = {}, houses = { ["US-Normal-Horde"] = {
      items = { [300] = History(W.ns, 7000), [200] = History(W.ns, 7000) }, fullScans = {}, hours = {}, names = {} } } })
    W:Advance(1)
    W:AddListing({ id = 300, suffix = EAGLE, price = 50000 }) W:AddListing({ id = 200, price = 3000 })
    W.G.ForeverHoursDB.suffixes[12718] = EAGLE
    W:OpenAH() W:Advance(1) Scan(W)
    local watch = W.G.ForeverHoursDB.watch
    eq(watch[300], nil) eq(watch["300:14303"], true) eq(watch[200], true) eq(House(W).mixed[300], true) eq(House(W).mixed[200], nil)
  end)

  test("the sell helper uses the game's own deposit, and follows the chosen duration", function()
    local W = World()
    Start(W, { [200] = History(W.ns, 90000) }, { settings = { openWithAH = false }, depositRate = {} })
    W:AddListing({ id = 200, price = 90000 })
    local F = { 1, 2, 4 }
    W.G.C_AuctionHouse.CalculateItemDeposit = function(_, d, q) return 4500 * F[d] * q end
    W.bags[0][1] = { id = 200, count = 1 }
    W:OpenAH() W:Advance(1)
    T.PutOnSale(W, 0, 1) W:Advance(2)
    eq(Helper(W):find("you keep ~7g 64s 99c", 1, true) ~= nil, true, Helper(W))
    W.G.SetCVar("auctionHouseDurationDropdown", 3)
    W.G.AuctionHouseFrame.ItemSellFrame:OnDurationUpdated()
    W:Advance(1)
    eq(Helper(W):find("you keep ~6g 74s 99c", 1, true) ~= nil, true, Helper(W))
  end)

  test("results that arrive in parts: your own auction further down isn't forgotten", function()
    local W = World()
    local ns = Start(W, { [100] = History(W.ns, 5000, { sold = 400, watched = 86400 }) })
    for i = 1, 5 do W:AddListing({ id = 100, qty = 5, price = 4000 + i }) end
    W:AddListing({ id = 100, qty = 20, price = 5000, mine = true })
    W:OpenAH() W:Advance(1)
    local C, page = W.G.C_AuctionHouse, 3
    local all = C.GetNumCommoditySearchResults
    C.GetNumCommoditySearchResults = function(id) return math.min(page, all(id)) end
    C.HasFullCommoditySearchResults = function() return page > 5 end
    C.SendSearchQuery({ itemID = 100, itemLevel = 0, itemSuffix = 0 }, {}, false) W:Advance(1)
    eq(#ns.mine, 1) eq(#ns.LadderFor(100), 3)
    page = 99
    W:Fire("COMMODITY_SEARCH_RESULTS_ADDED", 100) W:Advance(1)
    eq(#ns.mine, 1) eq(#ns.LadderFor(100), 5)
  end)

  test("starring an item while the sniper works out its list isn't lost; the key says it's getting ready", function()
    local W = World()
    local items = {}
    for i = 1, 300 do items[1000 + i] = History(W.ns, 5000, SOLD) end
    local ns = Start(W, items)
    W:OpenAH() W:Advance(25)
    ns.FRAME_MS = 0
    local before = #W.prints
    W:Hardware(W.G.ForeverHours_SniperStepKey)
    eq(#W.prints > before, true, "says something")
    ns.ToggleWatch(200)
    W:Hardware(ns.ToggleSniper) W:Advance(20)
    eq(ns.sniper.queue[1], 200)
  end)

  test("the wording is right when a price can't go any lower", function()
    local ns = World().ns
    eq(ns.UndercutText({ step = 100 }, 100), "matching") eq(ns.UndercutText({ step = 100 }, 200), "1s under")
  end)
end
