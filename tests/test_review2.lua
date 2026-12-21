-- What the second review of 2.0.0 found: each of these failed before its fix. Loaded by run.lua.
return function(T)
  local test, eq, World, Start, History, pure = T.test, T.eq, T.World, T.Start, T.History, T.pure
  local NOW = 1797940800

  local function Stats(price, more)
    local s = { nobs = 20, base = price, usual = price, low = price, min = price, qty = 10, turn = 20, conf = 1, hours = {}, days = 9, trend = 0, noise = 0 }
    for k, v in pairs(more or {}) do s[k] = v end
    return s
  end
  -- listings = { [id] = { {price, count}, ... } }
  local function Ctx(listings, more)
    local ctx = { now = NOW, cutPct = 5, dealPct = 5, minPrice = 100, minTurn = 0.5, undercut = { mode = "step" }, step = 1,
      buyPrice = function(id, qty) if listings[id] then return pure.LadderCost(listings[id], qty), "ah" end end }
    for k, v in pairs(more or {}) do ctx[k] = v end
    return ctx
  end

  ---------------------------------------------------------------- the maths
  test("what you make yourself is priced for the whole amount, not one batch times twenty", function()
    local ctx = Ctx({ [1] = { { 10, 1 }, { 900, 500 } } }, { recipesFor = function(id) return id == 2 and { { o = 2, n = 1, r = { { 1, 1 } } } } or nil end })
    eq(pure.CraftCost({ o = 3, n = 1, r = { { 20, 2 } } }, ctx).cost, 10 + 19 * 900)
  end)

  test("one reagent needed in two places doesn't count the cheap listing twice", function()
    local ctx = Ctx({ [1] = { { 10, 5 }, { 900, 500 } } }, { recipesFor = function(id) return id == 2 and { { o = 2, n = 1, r = { { 5, 1 } } } } or nil end })
    eq(pure.CraftCost({ o = 3, n = 1, r = { { 5, 1 }, { 5, 1 } } }, ctx).cost, 50 + 4500)
    eq(pure.CraftCost({ o = 3, n = 1, r = { { 5, 1 }, { 1, 2 } } }, ctx).cost, 50 + 4500, "also through something you make")
  end)

  test("300 random recipes: the cost is what buying everything it takes would really cost", function()
    math.randomseed(11)
    for _ = 1, 300 do
      local listings, made, need = {}, {}, {}
      for id = 1, 5 do
        local l, price = {}, math.random(1, 500)
        for i = 1, 6 do l[i] = { price, math.random(1, 40) } price = price + math.random(1, 900) end
        l[7] = { price, 1e6 }
        listings[id] = l
      end
      for id = 11, 12 do   -- only to be had by making them, always in whole crafts
        made[id] = { o = id, n = math.random(1, 3), r = { { math.random(1, 4), math.random(1, 5) }, { math.random(1, 4), math.random(1, 5) } } }
      end
      local recipe, exact = { o = 20, n = 1, r = {} }, true
      for i = 1, math.random(1, 4) do
        local id = math.random(1, 3) == 1 and math.random(11, 12) or math.random(1, 5)
        recipe.r[i] = { math.random(1, 9), id }
      end
      local crafts = math.random(1, 6)
      for _, p in ipairs(recipe.r) do
        local qty, m = p[1] * crafts, made[p[2]]
        if m then
          local times = math.ceil(qty / m.n)
          if times * m.n ~= qty then exact = false end   -- leftovers: they keep their share of the cost
          for _, q in ipairs(m.r) do need[q[2]] = (need[q[2]] or 0) + q[1] * times end
        else need[p[2]] = (need[p[2]] or 0) + qty end
      end
      local want = 0
      for id, n in pairs(need) do   -- one at a time, always the cheapest left
        local at, left = 1, listings[id][1][2]
        for _ = 1, n do
          if left == 0 then at = at + 1 left = listings[id][at][2] end
          want, left = want + listings[id][at][1], left - 1
        end
      end
      local c = pure.CraftCost(recipe, Ctx(listings, { recipesFor = function(id) return made[id] and { made[id] } end }), crafts)
      eq(#c.missing, 0)
      if exact then eq(c.cost, want) else assert(c.cost <= want and c.cost >= want / 3 - 5, c.cost .. " of " .. want) end
    end
  end)

  test("the daily figure buys the reagents for all of the day's crafts", function()
    local ctx = Ctx({ [1] = { { 100, 5 }, { 9000, 500 } } })
    local list = pure.BuildCraft({ { o = 2, n = 1, r = { { 5, 1 } } } }, function() return Stats(20000, { turn = 40 }) end, function() return 0 end, ctx)
    eq(#list, 1) assert(list[1].profit > 0)
    assert(list[1].perDay <= list[1].profit, "only the first craft pays, so a day can't bring more: " .. tostring(list[1].perDay))
  end)

  test("something bound to you is still worth what a vendor pays", function()
    local ctx = Ctx({ [1] = { { 10, 50 } } }, { soulbound = function() return true end })
    local r = pure.CraftResult({ o = 2, n = 1, r = { { 1, 1 } } }, Stats(5000), ctx, 100)
    eq(r.profit, 90) eq(r.vendor, true) eq(r.bound, true)
    eq(pure.CraftResult({ o = 2, n = 1, r = { { 1, 1 } } }, Stats(5000), ctx, 0).why, "soulbound")
  end)

  test("a required slot of any kind counts", function()
    local r = pure.ReadRecipe({ outputItemID = 5, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
      { required = true, reagentType = 1, dataSlotType = 1, quantityRequired = 1, reagents = { { itemID = 10 } } },
      { required = true, reagentType = 2, dataSlotType = 1, quantityRequired = 3, reagents = { { itemID = 11 } } },
      { required = true, reagentType = 0, dataSlotType = 1, quantityRequired = 1, reagents = {} } } }, 3)
    eq(#r.r, 3)
    local c = pure.CraftCost(r, Ctx({ [10] = { { 10, 5 } }, [11] = { { 20, 5 } } }))
    eq(c.cost, 70) eq(#c.missing, 1, "the slot that can't be priced is said")
  end)

  test("'one of its best hours' only when this hour's price is known to be good", function()
    local cur = pure.CurrentUTCHour(NOW)
    local function Row(hours)
      local stats = { [1] = Stats(5000, { hours = hours, days = 12 }) }
      return pure.BuildSell({ { id = 1, count = 1, vendor = 0 } }, stats, { now = NOW, cutPct = 5, undercut = { mode = "step" }, step = 1, lookahead = 12 })[1]
    end
    local hours = {} for h = 0, 23 do hours[h] = h == (cur + 5) % 24 and 115 or 95 end
    hours[cur] = nil
    eq(Row(hours).goodHour or false, false)
    hours[cur] = 115
    eq(Row(hours).goodHour, true)
  end)

  ---------------------------------------------------------------- in the mock game
  -- last seen `days` ago: still remembered, but nothing in the last 14 days
  local function Old(ns, price, days)
    local r = { lt = NOW - days * 86400, lq = 10, lm = price, lk = price, d = 5, c = 86400, lf = NOW - days * 86400, fq = 0, ta = 0, b = {}, m = {} }
    for d = days + 1, days + 5 do for k = 0, 3 do r.b[math.floor(NOW / 3600) - d * 24 + k * 5] = price end end
    return ns.Encode(r)
  end
  local function CountJobs(ns, name)
    local seen, job = { n = 0 }, ns.Job
    ns.Job = function(what, ...) if what == name then seen.n = seen.n + 1 end return job(what, ...) end
    return seen
  end

  test("back after 16 days: the lists don't keep updating for ever", function()
    local W = World() W.bags[0][1] = { id = 100, count = 40 } W.bags[0][2] = { id = 101, count = 12 } W.bags[0][3] = { id = 200, count = 1 }
    local ns = Start(W, { [100] = Old(W.ns, 1200, 16), [101] = Old(W.ns, 400, 16), [200] = History(W.ns, 95000, { sold = 9, watched = 86400 }) })
    ns.Show("sell") W:Advance(2)
    assert(T.FindText(W, W.G.ForeverHoursFrame, "Iron Sword")) eq(T.FindText(W, W.G.ForeverHoursFrame, "pdating prices"), nil)
    local jobs = CountJobs(ns, "warm") W:Advance(20) eq(jobs.n, 0, "background jobs while nothing changes")
    W:Check()
  end)

  test("scrolling while history is still being read: the new rows get theirs too", function()
    local W = World({ setup = function(W) for i = 1, 40 do W:AddItem(5000 + i, { name = "Item " .. i, class = 7, commodity = true }) end end })
    local items = {} for i = 1, 40 do items[5000 + i] = History(W.ns, 1000 + i, { sold = 40, watched = 86400 }) end
    local ns = Start(W, items)
    ns.FRAME_MS = 0
    local a, b = {}, {} for i = 1, 7 do a[i], b[i] = 5000 + i, 5020 + i end
    ns.Warm(a) W:Advance(1 / 60) ns.Warm(b) W:Advance(3)
    for i = 1, 7 do assert(ns.ReadyStats()[b[i]], "row " .. i) end
    W:Check()
  end)

  test("many starred items are read in the background", function()
    local W = World({ setup = function(W) for i = 1, 50 do W:AddItem(5000 + i, { name = "Item " .. i, class = 7, commodity = true }) end end })
    local items, watch = {}, {} for i = 1, 50 do items[5000 + i], watch[5000 + i] = History(W.ns, 1000 + i, { sold = 40, watched = 86400 }), true end
    local ns = Start(W, items, { watch = watch })
    ns.Store().stats = {}
    local n, st = 0, ns.Store() local real = st.Stats
    st.Stats = function(self, id, now) if not self:HasStats(id, now) then n = n + 1 end return real(self, id, now) end
    ns.Show("now") assert(n <= 2, n .. " read in one go")
    W:Advance(2) ns.Show("shop") W:Advance(1) eq(#ns.BuildShop(watch, ns.ReadyStats(), ns.Context()), 50)
    eq(ns.ReadyStats()[5001] ~= nil, true) W:Check()
  end)

  local function Craft(more, items, setup)
    local W = World({ setup = function(W)
      W:AddItem(110, { name = "Copper Bar", vendor = 10, class = 7, commodity = true })
      W:AddItem(112, { name = "Copper Axe", vendor = 100, class = 2, quality = 2 })
      W:AddItem(113, { name = "Rare Dust", class = 7, commodity = true })
      W:AddListing({ id = 112, price = 20000 })
      if setup then setup(W) end
    end })
    local all = { [112] = History(W.ns, 20000, { sold = 40, watched = 86400, lf = NOW - 1800 }) }
    for k, v in pairs(items and items(W.ns) or {}) do all[k] = v end
    return W, Start(W, all, more)
  end

  test("too few listed: the rest is counted at the normal price and marked, or the price is missing", function()
    local W, ns = Craft(nil, function(ns) return { [110] = History(ns, 900, { sold = 400, watched = 86400, lf = NOW - 1800 }) } end, function(W)
      W:AddListing({ id = 110, qty = 1, price = 10 }) W:AddListing({ id = 113, qty = 1, price = 10 })
      W:AddRecipe({ id = 1, name = "Copper Axe", makes = 112, reagents = { { 110, 20 } } })
      W:AddRecipe({ id = 2, name = "Dusty Axe", makes = 112, reagents = { { 113, 20 } } })
    end)
    W:OpenAH() W:Advance(1) T.Scan(W)
    local r = ns.JudgeRecipe(1)
    assert(r.cost >= 19 * 850, "cost " .. r.cost) eq(r.estimate, true)
    r = ns.JudgeRecipe(2) eq(r.profit, nil) eq(r.why, "missing") eq(r.missing[1], 113)
    W:Check()
  end)

  test("the Crafting list catches up with a price that changed right after it was made", function()
    local W, ns = Craft(nil, nil, function(W)
      W:AddListing({ id = 110, qty = 100, price = 100 }) W:AddRecipe({ id = 1, name = "Copper Axe", makes = 112, reagents = { { 110, 5 } } })
    end)
    W:OpenAH() W:Advance(1) T.Scan(W) W:OpenProfession() W:Advance(1)
    ns.Show("craft") W:Advance(2) eq(ns.CraftList()[1].cost, 500)
    ns.ladder[110], ns.ladderAt[110], ns.live[110] = { { 3000, 100 } }, ns.Now(), { price = 3000, ts = ns.Now() }
    ns.Changed("prices") W:Advance(30)
    eq(ns.craftList[1].cost, 15000)
    W:Check()
  end)

  test("the Crafting list drops listings when they turn an hour old", function()
    local W, ns = Craft(nil, function(ns) return { [110] = History(ns, 9000, { sold = 400, watched = 86400 }) } end, function(W)
      W:AddListing({ id = 110, qty = 100, price = 100 }) W:AddRecipe({ id = 1, name = "Copper Axe", makes = 112, reagents = { { 110, 1 } } })
    end)
    W:OpenAH() W:Advance(1) T.Scan(W) W:OpenProfession() W:Advance(1) W:CloseAH()
    W:Advance(3600 - W.now % 3600 + 300, 10)   -- into the next hour, so the hour itself doesn't turn again below
    for id in pairs(ns.ladderAt) do ns.ladderAt[id] = ns.Now() - 3000 if ns.live[id] then ns.live[id].ts = ns.Now() - 3000 end end
    ns.Changed("recipes") ns.Show("craft") W:Advance(3) eq(ns.CraftList()[1].cost, 100)
    W:Advance(960, 10) ns.CraftList() W:Advance(2)
    local r = ns.CraftList()[1]
    assert(not r or r.estimate and r.cost > 100, "still counting old listings as today's")
    W:Check()
  end)

  test("recipes: somebody else's profession isn't yours, and one you dropped stops giving advice", function()
    local W, ns = Craft(nil, nil, function(W) W:AddRecipe({ id = 1, name = "Copper Axe", makes = 112, reagents = { { 110, 5 } } }) end)
    for _, name in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsTradeSkillGuildMember" }) do
      local real = W.G.C_TradeSkillUI[name]
      W.G.C_TradeSkillUI[name] = function() return true, "Somebody" end
      W:OpenProfession() W:Advance(1) eq(next(ns.MyRecipes()), nil, name)
      W.G.C_TradeSkillUI[name] = real
    end
    W:OpenProfession() W:Advance(1) assert(ns.MyRecipes()[1])
    W.professions = { { "Cooking", 185 } } W:Fire("SKILL_LINES_CHANGED") eq(next(ns.MyRecipes()), nil, "dropped")
    W.professions = {} W:Fire("SKILL_LINES_CHANGED") assert(ns.MyRecipes()[1], "not known yet, as while logging in: keep them")
    W.professions = { { "Blacksmithing", 164 } } W:Fire("SKILL_LINES_CHANGED") assert(ns.MyRecipes()[1], "learned again")
    W:Check()
  end)

  test("recipes arrive although the window opened with an empty list", function()
    local W, ns = Craft(nil, nil, function(W) W:AddRecipe({ id = 1, name = "Copper Axe", makes = 112, reagents = { { 110, 5 } } }) end)
    local C, ready = W.G.C_TradeSkillUI, false
    local real, fire = C.GetFilteredRecipeIDs, W.Fire
    C.GetFilteredRecipeIDs = function() return ready and real() or {} end
    function W:Fire(e, ...) if e == "TRADE_SKILL_LIST_UPDATE" then ready = true end return fire(self, e, ...) end
    W:OpenProfession() W:Advance(2) assert(ns.MyRecipes()[1])
    W:Check()
  end)

  test("a craft that only a vendor buys turns up once the game knows the item", function()
    local W, ns = Craft(nil, nil, function(W)
      W:AddItem(115, { name = "Odd Nail", vendor = 100, class = 7, commodity = true })
      W:AddListing({ id = 110, qty = 100, price = 10 }) W:AddRecipe({ id = 1, name = "Odd Nail", makes = 115, reagents = { { 110, 1 } } })
    end)
    W:OpenAH() W:Advance(1) T.Scan(W)
    local real, cold = W.G.C_Item.GetItemInfo, true
    W.G.C_Item.GetItemInfo = function(id) if cold then return nil end return real(id) end
    W:OpenProfession() W:Advance(1) ns.Show("craft") W:Advance(2) eq(#ns.CraftList(), 0)
    cold = false W:Advance(12) eq(#ns.craftList, 1) eq(ns.craftList[1].profit, 90)
    W:Check()
  end)

  test("Search reagents: materials of what you make yourself too, and each item once", function()
    local W, ns = Craft(nil, nil, function(W)
      W:AddItem(116, { name = "Copper Ore", class = 7, commodity = true })
      W:AddListing({ id = 116, qty = 100, price = 10 })
      W:AddRecipe({ id = 1, name = "Copper Axe", makes = 112, reagents = { { 110, 3 }, { 116, 2 } } })
      W:AddRecipe({ id = 2, name = "Copper Bar", makes = 110, reagents = { { 116, 2 } } })
    end)
    W:OpenAH() W:Advance(1) T.Scan(W) W:OpenProfession() W:Advance(1)
    local need = {} for _, e in ipairs(ns.ReagentSearch(ns.JudgeRecipe(1))) do assert(not need[e.k], "twice") need[e.k] = e.need end
    eq(need[116], 8) eq(need[110], 3)
    W:Check()
  end)

  test("notes on the Right now rows are never cut off", function()
    local W = World({ setup = function(W)
      for i = 1, 30 do W:AddListing({ id = 100, qty = 20, price = 1000 + i * 10 }) end
    end })
    W.bags[0][1] = { id = 100, count = 400 }
    local ns = Start(W, { [100] = History(W.ns, 1234, { sold = 400, watched = 86400, lf = NOW - 1800, qty = 700 }) })
    W:OpenAH() W:Advance(1) T.Scan(W) ns.Show("now") W:Advance(2)
    assert(T.FindText(W, W.G.ForeverHoursFrame, "ignoring")) eq(T.FindText(W, W.G.ForeverHoursFrame, "~1 days"), nil)
    for _, d in ipairs(W:DrawList(W.G.ForeverHoursFrame)) do
      if d.f.__type == "FontString" then assert(not d.f:IsTruncated(), "cut off: " .. tostring(d.f:GetText())) end
    end
    W:Check()
  end)

  test("nothing in the crafting panel is cut off", function()
    local W = Craft(nil, nil, function(W)
      W:AddItem(2320, { name = "Coarse Thread", class = 7, commodity = true })
      W:AddItem(2321, { name = "Außergewöhnlich feiner Seidenfaden der Schattenweber", class = 7, commodity = true })
      W:AddItem(118, { name = "Schwerer verzauberter Runenstoffballen des Meisters", class = 7, commodity = true })
      W:AddRecipe({ id = 1, name = "a", makes = 112, reagents = { { 2320, 5 } } })
      W:AddRecipe({ id = 2, name = "b", makes = 112, reagents = { { 118, 5 }, { 2321, 2 }, { 113, 2 } } })
    end)
    W:OpenProfession() W:Advance(1)
    for id = 1, 2 do
      W:PickRecipe(id) W:Advance(1)
      for _, d in ipairs(W:DrawList(W.G.ProfessionsFrame)) do
        if d.f.__type == "FontString" then assert(not d.f:IsTruncated(), "cut off: " .. tostring(d.f:GetText())) end
      end
    end
    W:Check()
  end)

  local function Shop(more)
    local W = World({ setup = function(W)
      W:AddListing({ id = 100, qty = 20, price = 1000 }) W:AddListing({ id = 101, qty = 50, price = 400 }) W:AddListing({ id = 200, price = 60000 })
    end })
    local ns = Start(W, { [100] = History(W.ns, 1234, { sold = 400, watched = 86400 }) }, more)
    W:OpenAH() W:Advance(1) ns.OpenAHTab("shop") W:Advance(0.5)
    return W, ns
  end

  test("a slow answer to the last search never lands in the next one", function()
    local W, ns = Shop()
    local a, b = W.items[100].name, W.items[101].name
    W.ah.latency = 1
    W:Hardware(ns.SearchFor, { { t = a } }, a) W:Advance(0.4)
    W:Hardware(ns.SearchFor, { { t = b } }, b) W:Advance(6)
    eq(ns.search.running, false) eq(#ns.search.rows, 1) eq(ns.search.rows[1].key, 101)
    -- one that's never answered doesn't hold up the next for ever
    W.ah.latency = 1000 W:Hardware(ns.SearchFor, { { t = a } }, a) W:Advance(0.4)
    W.ah.latency = 0.2 W:Hardware(ns.SearchFor, { { t = b } }, b) W:Advance(12)
    eq(#ns.search.rows, 1) eq(ns.search.rows[1].key, 101)
    W:Check()
  end)

  test("the sniper's last answer doesn't land in your search", function()
    local W, ns = Shop({ watch = { [100] = true } })
    ns.OpenAHTab("home") W.ah.latency = 1
    W:Hardware(ns.ToggleSniper) for _ = 1, 600 do W:Advance(0.05) if ns.sniper.current then break end end
    assert(ns.sniper.current, "the sniper searched")
    W:Hardware(function() ns.OpenAHTab("shop") ns.SearchFor({ { t = W.items[101].name } }, "x") end) W:Advance(6)
    eq(#ns.search.rows, 1) eq(ns.search.rows[1].key, 101)
    W:Check()
  end)

  test("a price that doesn't match the list is pointed out before you confirm", function()
    local W, ns = Shop()
    W:Hardware(ns.SearchFor, { { k = 101 } }, "x") W:Advance(2)
    ns.RequestListings("shop", ns.PlainKey(101)) W:Advance(1)
    W.ah.latency = 1000 W:Hardware(ns.AskPrice, 101, 1) W:Advance(0.5) eq(ns.buy.state, "asking")
    ns.OnPriceQuoted(1010, 1010)   -- very late: the answer for another item
    eq(ns.buy.state, "quoted") assert((ns.buy.note or ""):find("list"), "says so: " .. tostring(ns.buy.note))
    ns.OnPriceQuoted(400, 400) eq(ns.buy.total, 400)
    W:Check()
  end)

  test("posting right after several pieces of gear isn't mistaken for the last of them", function()
    local W = World() W.bags[0][1] = { id = 200, count = 1 } W.bags[0][2] = { id = 200, count = 1 } W.bags[0][3] = { id = 101, count = 12 }
    local ns = Start(W, { [101] = History(W.ns, 400, { sold = 400, watched = 86400 }) })
    W:OpenAH() W:Advance(1)
    local S = ns.sell
    S.busy, S.last, S.series = W.G.GetTime(), { name = "x", qty = 2, price = 5, key = 200 }, { done = 0, created = 0, total = 2 }
    ns.OnSeriesUpdate(2, 2) eq(S.busy, nil)   -- this server never said the auctions were made one by one
    S.busy, S.last = W.G.GetTime(), { name = "y", qty = 12, price = 5, key = 101 }
    ns.OnAuctionCreated() eq(S.busy, nil, "the second one is up")
    W:Check()
  end)
end
