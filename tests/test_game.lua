-- Tests that run the whole addon in the mock client. Loaded by run.lua.
return function(T)
  local test, eq, dir = T.test, T.eq, T.dir
  local Mock, api = dofile(T.here .. "mock.lua"), dofile(T.here .. "forever_api.lua")
  local NOW, HOUR, DAY = 1797940800, 3600, 86400
  T.Mock, T.api = Mock, api

  -- real Forever ids: the suffix's bonus ID in item links, and its (different) ID in auction house item keys
  local SUFFIXES = { [14303] = { bonus = 12718, name = "of the Eagle" }, [14305] = { bonus = 12721, name = "of the Monkey" } }

  local function World(opts)
    opts = opts or {}
    local W = Mock.new({ api = api, now = opts.now or NOW, suffixes = SUFFIXES, uiScale = opts.uiScale, date = opts.date })
    W:AddItem(100, { name = "Copper Ore", vendor = 5, class = 7, commodity = true, stack = 20 })
    W:AddItem(101, { name = "Linen Cloth", vendor = 13, class = 7, commodity = true, stack = 20 })
    W:AddItem(200, { name = "Iron Sword", vendor = 10000, class = 2, quality = 2, level = 30 })
    W:AddItem(300, { name = "Scouting Tunic", vendor = 900, class = 4, quality = 2, level = 24 })
    if opts.setup then opts.setup(W) end
    W:LoadAddon(dir)
    return W
  end
  T.World = World

  -- enough saved history to trust an item: `days` days, `perDay` sightings, optional sales speed
  local function History(ns, price, opts)
    opts = opts or {}
    local r = { lt = opts.lt or NOW - 1800, lq = opts.qty or 10, lm = price, lk = price, d = opts.sold or 0, c = opts.watched or 0, lf = opts.lf or 0, fq = 0, ta = 0, b = {}, m = {} }
    local h = math.floor(NOW / HOUR)
    for d = 1, opts.days or 10 do for k = 0, (opts.perDay or 4) - 1 do r.b[h - d * 24 + k * 5] = price end end
    return ns.Encode(r)
  end
  T.History = History

  local function Start(W, items, more)
    local db = { version = 3, settings = {}, watch = {}, alts = { Tester = true }, rulesOverride = {},
      houses = { ["US-Normal-Horde"] = { items = items or {}, fullScans = {}, hours = {}, names = {} } } }
    for k, v in pairs(more or {}) do db[k] = v end
    W:Login(db)
    W:Advance(1)
    return W.ns
  end
  T.Start = Start

  local function Scan(W)
    W:Hardware(W.ns.StartScan)
    W:Advance(8)
    eq(W.ns.scan.state, "idle", "scan finished")
  end
  T.Scan = Scan
  local function House(W) return W.G.ForeverHoursDB.houses[W.ns.HouseKey()] end
  T.House = House

  ------------------------------------------------------------------ your nine suspicions
  test("#1 the first full scan of an hour is kept, even after the record is saved and reloaded", function()
    local W = World()
    local st = W.ns.OpenStore({})
    local t = NOW - NOW % HOUR
    st:Observe(1, t + 60, 1000, 1050, 5)
    st:Flush() st:Evict()                       -- what the end of every scan does
    st:Observe(1, t + 1200, 700, 750, 5)        -- second scan, 19 minutes later
    eq(st:Get(1).b[math.floor(t / HOUR)], 1000, "first scan's price")
  end)

  test("#2 the price behind a deal's profit is the price we suggest posting at", function()
    local W = World()
    local ns = W.ns
    local s = { base = 10000, low = 10000, usual = 10000, turn = 10, qty = 20, nobs = 30, conf = 1, hours = {}, noise = 0 }
    local ctx = { now = NOW, dealPct = 10, cutPct = 5, minPrice = 100, minTurn = 0.5 }
    local d = ns.DealFor(1, { { 5000, 2 }, { 9800, 5 } }, s, ctx, 0, "test", NOW, { { 5000, 2 }, { 9800, 5 } })
    eq(d.post, (ns.PostPrice(s, { { 9800, 5 } }, nil, ctx)))
  end)

  local function PutOnSale(W, bag, slot)
    W:Hardware(function() W.G.AuctionHouseFrame:SetPostItem(W.G.ItemLocation:CreateFromBagAndSlot(bag, slot)) end)
    W:Advance(1)
  end
  T.PutOnSale = PutOnSale
  local function FindText(W, root, text)
    for _, d in ipairs(W:DrawList(root)) do
      if d.f.__type == "FontString" and Mock.Strip(d.f:GetText()):find(text, 1, true) then return d.f end
    end
  end
  T.FindText = FindText

  test("#3 where the game only takes whole silver, every suggested price is whole silver", function()
    local W = World()
    local ns = Start(W, { [100] = History(W.ns, 1234, { sold = 400, watched = 86400 }) })
    W.ah.copper = false
    W.bags[0][1] = { id = 100, count = 20 }
    W:AddListing({ id = 100, qty = 5, price = 1300 })
    W:OpenAH() W:Advance(1)
    PutOnSale(W, 0, 1)
    local use = FindText(W, W.G.AuctionHouseFrame, "Use")
    W:Click(use:GetParent())
    eq(W.G.AuctionHouseFrame.CommoditiesSellFrame.PriceInput:GetAmount(), 1200)
    W:Click(W.G.AuctionHouseFrame.CommoditiesSellFrame.PostButton)
    W:Advance(1)
    W:Check()
    ns.Show("sell") W:Advance(1)
    local rows = ns.BuildSell({ { id = 100, count = 5, vendor = 5 } }, ns.GetStats(), ns.Context())
    eq(rows[1].post % 100, 0, "My Bags price")
  end)

  test("#4 gear in your bags uses the game's own deposit for the chosen duration", function()
    local W = World()
    Start(W, { [200] = History(W.ns, 90000) })
    W.bags[0][1] = { id = 200, count = 1 }
    W:OpenAH() W:Advance(1)
    local bag = W.ns.BagItems()
    local ctx = W.ns.Context()
    local row = W.ns.BuildSell(bag, W.ns.GetStats(), ctx)[1]
    -- medium duration: 3,000c; half of listings fail when speed is unknown, so one lost deposit on average
    eq(row.ahEach, math.floor(row.post * 0.95 - 3000))
    W.cvars.auctionHouseDurationDropdown = "3"
    row = W.ns.BuildSell(bag, W.ns.GetStats(), W.ns.Context())[1]
    eq(row.ahEach, math.floor(row.post * 0.95 - 6000), "long duration")
  end)

  test("#5 the reagent bag counts", function()
    local W = World()
    W.bags[5] = { size = 32, [3] = { id = 101, count = 40 } }
    Start(W)
    local bag = W.ns.BagItems()
    eq(#bag, 1) eq(bag[1].count, 40)
  end)

  test("#6 a pile the market can't absorb isn't valued as if it all sells", function()
    local W = World()
    -- 2 sell a day; you hold 100. At most about 5 days' worth sells at the full price.
    local s = { base = 1000, low = 1000, usual = 1000, turn = 2, qty = 5, nobs = 30, conf = 1, hours = {}, noise = 0 }
    local rows, total = W.ns.BuildSell({ { id = 1, count = 100, vendor = 10 } }, { [1] = s }, { now = NOW, cutPct = 5 })
    local r = rows[1]
    eq(r.advice, "saturated")
    eq(r.value, r.ahEach * 10 + 10 * 90) eq(total, r.value)
  end)

  test("#7 Blackwater is recognised in every language when the auctioneer can't be read", function()
    local W = World()
    W.areas = { [35] = "Beutebucht", [976] = "Gadgetzan", [2255] = "Ewige Warte" }
    W.locale, W.zone, W.subzone = "deDE", "Schlingendorntal", "Beutebucht"
    Start(W)
    W.G.UnitExists = function(u) return u == "player" end
    W:OpenAH() W:Advance(1)
    eq(W.ns.HouseKey(), "US-Normal-Blackwater")
  end)

  test("#8 with the AH open and nothing changing, lists aren't rebuilt and rows aren't redrawn", function()
    local W = World()
    Start(W, { [100] = History(W.ns, 1234, { sold = 400, watched = 86400 }) }, { settings = {} })
    W:OpenAH() W:Advance(3)
    W.ns.Show("deals") W:Advance(2)
    local built, filled = 0, 0
    local list, name = W.ns.DealList, W.ns.ItemName
    W.ns.DealList = function(...) built = built + 1 return list(...) end
    W.ns.ItemName = function(...) filled = filled + 1 return name(...) end
    W:Advance(10)
    for _ = 1, 10 do W:Fire("BAG_UPDATE_DELAYED") W:Advance(0.5) end
    eq(built, 0, "deal list rebuilds") eq(filled, 0, "row redraws")
  end)

  test("#9 Find and Use never post, buy or cancel by themselves", function()
    local W = World()
    Start(W, { [100] = History(W.ns, 1234, { sold = 400, watched = 86400 }) })
    W.bags[0][1] = { id = 100, count = 20 }
    W:AddListing({ id = 100, qty = 5, price = 1300 })
    W:OpenAH() W:Advance(1)
    W:Hardware(W.ns.SearchAH, 100) W:Advance(1)
    PutOnSale(W, 0, 1)
    W:Click(FindText(W, W.G.AuctionHouseFrame, "Use"):GetParent())
    W:Check()
    eq(W.ah.calls == nil or #W.ah.calls == 0, true, "restricted calls made")
    W:Click(W.G.AuctionHouseFrame.CommoditiesSellFrame.PostButton)
    W:Check()
    eq(#W.ah.calls, 1, "Blizzard's own Post button still posts")
  end)

  ------------------------------------------------------------------ more found on the way
  test("scans price each random suffix separately", function()
    local W = World()
    W:AddListing({ id = 300, suffix = 14303, price = 50000 })
    W:AddListing({ id = 300, suffix = 14305, price = 2000 })
    Start(W) W:OpenAH() W:Advance(1)
    Scan(W)
    local n, plain = 0, House(W).items[300]
    for k in pairs(House(W).items) do if tostring(k):find("^300:") then n = n + 1 end end
    eq(n, 2, "records for the two suffixes") eq(plain, nil, "no mixed record")
    local link = W:Link(300, 14303)
    eq(W.ns.Store():Get(W.ns.KeyFromLink(link)).lm, 50000, "looked up by item link")
  end)

  test("a scan and a browse search file suffix gear under the same key", function()
    local W = World()
    W:AddListing({ id = 300, suffix = 14303, price = 50000 })
    Start(W) W:OpenAH() W:Advance(1)
    Scan(W)
    W.G.C_AuctionHouse.SendBrowseQuery({ searchString = "Scouting", sorts = {}, filters = {} })
    W:Advance(3) W:CloseAH() W:Advance(1) W:Logout()
    local keys = {}
    for k in pairs(House(W).items) do keys[#keys + 1] = tostring(k) end
    eq(table.concat(keys, " "), "300:14303")
    eq(W.ns.KeyFromLink(W:Link(300, 14303)), "300:14303", "links now use the auction house's suffix")
    W:Check()
  end)

  test("auctions of your other characters aren't competition", function()
    local W = World()
    Start(W, { [200] = History(W.ns, 90000) })
    W:AddListing({ id = 200, price = 80000, account = true })
    W:AddListing({ id = 200, price = 95000 })
    W:OpenAH() W:Advance(1)
    W.G.C_AuctionHouse.SendSearchQuery({ itemID = 200, itemLevel = 30, itemSuffix = 0 }, {}, false)
    W:Advance(1)
    eq(W.ns.LadderFor(200)[1][1], 95000)
  end)

  test("an item with no listings left clears the old ones", function()
    local W = World()
    Start(W, { [200] = History(W.ns, 90000) })
    local l = W:AddListing({ id = 200, price = 80000 })
    W:OpenAH() W:Advance(1)
    local q = function() W.G.C_AuctionHouse.SendSearchQuery({ itemID = 200, itemLevel = 30, itemSuffix = 0 }, {}, false) W:Advance(1) end
    q() eq(#W.ns.LadderFor(200), 1)
    for i, x in ipairs(W.ah.listings) do if x == l then table.remove(W.ah.listings, i) end end
    q() eq(#W.ns.LadderFor(200), 0)
  end)

  test("a blocked action that isn't a search doesn't switch the sniper off", function()
    local W = World()
    Start(W, { [100] = History(W.ns, 5000, { sold = 400, watched = 86400 }) })
    W:OpenAH() W:Advance(2)
    W:Hardware(W.ns.ToggleSniper)
    W:Advance(1)
    W:Fire("ADDON_ACTION_BLOCKED", "ForeverHours", "Frame:SetPoint()")
    eq(W.ns.sniper.active, true) eq(W.ns.sniperBlocked or false, false)
    W:Fire("ADDON_ACTION_BLOCKED", "ForeverHours", "C_AuctionHouse.SendBrowseQuery()")
    eq(W.ns.sniper.active, false) eq(W.ns.sniperBlocked, true)
  end)

  test("closing the AH before scan data arrives ends the scan at once", function()
    local W = World()
    W:AddListing({ id = 100, qty = 5, price = 1300 })
    Start(W) W:OpenAH() W:Advance(1)
    W:Hardware(W.ns.StartScan) W:CloseAH()
    W:Advance(0.5)
    eq(W.ns.scan.state, "idle")
    W:Check()
  end)

  test("a computer clock that jumped back can't lock scanning for more than 15 minutes", function()
    local W = World()
    Start(W, {}, { lastReplicate = NOW + 5 * DAY })
    eq(W.ns.ScanCooldown() <= 900, true, "cooldown " .. W.ns.ScanCooldown())
  end)

  test("best hours follow your clock through a daylight-saving change", function()
    local change = NOW - 5 * DAY
    local function off(t) return t < change and 2 * HOUR or HOUR end     -- clocks go back an hour, 5 days ago
    local W = World({ date = function(f, t)
      t = math.floor(t or NOW)
      if f:sub(1, 1) == "!" then return os.date(f, t) end
      return os.date("!" .. f, t + off(t))
    end })
    local ns = W.ns
    local st = ns.OpenStore({})
    -- cheap every day at 18:00 local time
    for d = 1, 13 do
      for lh = 0, 23, 3 do
        local localMidnight = NOW - d * DAY - (NOW % DAY)
        local t = localMidnight + lh * HOUR
        t = t - off(t)
        st:Observe(1, t + 60, lh == 18 and 700 or 1000, 1000, 5)
      end
    end
    local s = st:Stats(1, NOW)
    local pat = ns.Pattern(s)
    assert(pat, "pattern found")
    eq((ns.HourLabel(pat.lowH, NOW)), "18:00")
    eq(pat.lowPct < 80, true, "the dip isn't smeared over two hours: " .. pat.lowPct)
  end)
end
