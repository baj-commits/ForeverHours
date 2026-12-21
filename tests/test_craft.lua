-- Crafting costs and profits, and the "right now" screen: the maths. Loaded by run.lua.
return function(T)
  local test, eq, ns = T.test, T.eq, T.pure
  local NOW = 1797940800
  local function Stats(price, more)
    local s = { nobs = 20, base = price, usual = price, low = price, min = price, qty = 10, turn = 20, conf = 1, hours = {}, days = 9, trend = 0, noise = 0 }
    for k, v in pairs(more or {}) do s[k] = v end
    return s
  end
  local function Ctx(prices, more)
    local ctx = { now = NOW, cutPct = 5, dealPct = 5, minPrice = 100, minTurn = 0.5, undercut = { mode = "step" }, step = 1,
      buyPrice = function(id, qty) local p = prices[id] if p then return p[1] * qty, p[2] end end }
    for k, v in pairs(more or {}) do ctx[k] = v end
    return ctx
  end

  test("a recipe's cost adds up, vendor supplies included", function()
    local c = ns.CraftCost({ o = 1, n = 1, r = { { 4, 10 }, { 2, 11 } } }, Ctx({ [10] = { 250, "ah" }, [11] = { 100, "vendor" } }))
    eq(c.cost, 1200) eq(#c.missing, 0) eq(c.estimate, false) eq(c.parts[2].how, "vendor")
    c = ns.CraftCost({ o = 1, n = 1, r = { { 4, 10 }, { 2, 11 } } }, Ctx({ [10] = { 250, "usual" }, [11] = { 100, "vendor" } }))
    eq(c.estimate, true)
  end)

  test("a missing reagent price is said, never counted as zero", function()
    local r = ns.CraftResult({ o = 1, n = 1, r = { { 4, 10 }, { 2, 12 } } }, Stats(5000), Ctx({ [10] = { 250, "ah" } }))
    eq(r.profit, nil) eq(r.why, "missing") eq(r.missing[1], 12)
    r = ns.CraftResult({ o = 1, n = 1, r = { { 4 } } }, Stats(5000), Ctx({}))   -- needs a currency, not an item
    eq(r.profit, nil) eq(r.why, "missing")
  end)

  test("reagents you can make yourself are counted at the cheaper way", function()
    local cloth = { o = 20, n = 1, r = { { 2, 10 } } }
    local recipes = { [20] = cloth }
    local ctx = Ctx({ [10] = { 100, "ah" }, [20] = { 500, "ah" } }, { recipesFor = function(id) return { recipes[id] } end })
    local c = ns.CraftCost({ o = 30, n = 1, r = { { 3, 20 } } }, ctx)
    eq(c.cost, 600) eq(c.parts[1].how, "make")
    ctx = Ctx({ [10] = { 400, "ah" }, [20] = { 500, "ah" } }, { recipesFor = ctx.recipesFor })
    eq(ns.CraftCost({ o = 30, n = 1, r = { { 3, 20 } } }, ctx).cost, 1500, "buying is cheaper")
    -- two recipes that make each other (transmutes) don't loop
    recipes[10] = { o = 10, n = 1, r = { { 1, 20 } } }
    eq(ns.CraftCost(cloth, Ctx({ [20] = { 50, "ah" } }, { recipesFor = ctx.recipesFor })).cost ~= nil, true)
    eq(ns.CraftCost({ o = 30, n = 1, r = { { 1, 20 } } }, Ctx({}, { recipesFor = ctx.recipesFor })).missing[1], 20)
  end)

  test("profit is the sale after the fee, times how many it makes, minus the cost", function()
    local s = Stats(1000)
    local ctx = Ctx({ [10] = { 100, "ah" } })
    local r = ns.CraftResult({ o = 1, n = 2.5, r = { { 4, 10 } } }, s, ctx)
    eq(r.net, ns.NetSale(1, s, ctx, r.post)) eq(r.profit, math.floor(r.net * 2.5 - 400 + 0.5))
    assert(r.net <= 950, "the fee is off")
    -- a vendor pays more than the auction house brings in
    r = ns.CraftResult({ o = 1, n = 1, r = { { 4, 10 } } }, s, ctx, 990)
    eq(r.vendor, true) eq(r.profit, 590)
    eq(ns.CraftResult({ o = 1, n = 1, r = { { 4, 10 } } }, nil, ctx).why, "nosale")
    eq(ns.CraftResult({ n = 1, r = { { 4, 10 } } }, nil, ctx).why, "noitem")
    ctx.soulbound = function() return true end
    eq(ns.CraftResult({ o = 1, n = 1, r = { { 4, 10 } } }, s, ctx).why, "soulbound")
  end)

  test("the crafting list ranks by what you could earn a day", function()
    local prices = { [10] = { 100, "ah" } }
    local recipes = {
      [1] = { o = 101, n = 1, r = { { 1, 10 } } },   -- big profit, hardly sells
      [2] = { o = 102, n = 1, r = { { 1, 10 } } },   -- small profit, sells well
      [3] = { o = 103, n = 1, r = { { 1, 10 } } },   -- a loss
      [4] = { o = 104, n = 1, r = { { 1, 99 } } },   -- price missing
      [5] = { o = 102, n = 1, r = { { 5, 10 } } },   -- a dearer way to make 102
      [6] = { n = 1, r = { { 1, 10 } } },            -- an enchant
      [7] = { o = 107, n = 1, r = { { 1, 10 } } },   -- never sells
    }
    local stats = { [101] = Stats(5000, { turn = 0.5 }), [102] = Stats(1000, { turn = 200 }), [103] = Stats(90), [104] = Stats(5000), [107] = Stats(5000, { turn = 0 }) }
    local list = ns.BuildCraft(recipes, function(id) return stats[id] end, function() return 0 end, Ctx(prices))
    eq(#list, 3) eq(list[1].id, 102) eq(list[1].recipe, 2) eq(list[2].id, 101) eq(list[3].id, 104) eq(list[3].profit, nil)
  end)

  test("reading a recipe: only what's required, and any choice of reagent", function()
    local r = ns.ReadRecipe({ outputItemID = 5, quantityMin = 1, quantityMax = 4, reagentSlotSchematics = {
      { required = true, reagentType = 1, dataSlotType = 1, quantityRequired = 2, reagents = { { itemID = 10 }, { itemID = 11 } } },
      { required = false, reagentType = 0, dataSlotType = 1, quantityRequired = 1, reagents = { { itemID = 12 } } } } }, 3)
    eq(r.o, 5) eq(r.n, 2.5) eq(#r.r, 1) eq(r.r[1][1], 2) eq(r.r[1][3], 11)
    eq(ns.CraftCost(r, Ctx({ [10] = { 90, "ah" }, [11] = { 70, "ah" } })).cost, 140, "the cheaper of the two")
    eq(ns.ReadRecipe({ reagentSlotSchematics = {} }, 3), nil)
  end)

  test("buying several from a list of listings costs what the listings say", function()
    eq(ns.LadderCost({ { 10, 5 }, { 20, 5 } }, 7), 90)
    local total, there = ns.LadderCost({ { 10, 5 }, { 20, 5 } }, 12)
    eq(total, 190) eq(there, 10) eq(ns.LadderCost({}, 3), nil)
  end)

  test("right now: a few of the best things, never the same item twice, never stale deals", function()
    local from = {
      deals = { { id = 1, ts = NOW - 60, profit = 900 }, { id = 2, ts = NOW - 7200, profit = 800 }, { id = 3, ts = NOW, profit = 700 }, { id = 4, ts = NOW, profit = 600 } },
      sell = { { id = 5, nodata = true }, { id = 6, advice = "wait", value = 50 }, { id = 7, advice = "now", value = 40 } },
      shop = { { id = 1, cheapNow = true }, { id = 8, cheapNow = true } },
      craft = { { id = 9, profit = 100 }, { id = 10 } },
      farm = { { id = 11, perDay = 500 } },
    }
    local ids = {}
    for _, r in ipairs(ns.BuildNow(from, { now = NOW })) do ids[#ids + 1] = r.verb .. r.id end
    eq(table.concat(ids, " "), "Buy1 Buy3 Sell7 Buy8 Craft9 Farm11")
    eq(#ns.BuildNow({}, { now = NOW }), 0)
    -- little to do of one kind: more of the others, up to 6 in all, still grouped and never twice
    local function Ids(f) local t = {} for _, r in ipairs(ns.BuildNow(f, { now = NOW })) do t[#t + 1] = r.verb .. r.id end return table.concat(t, " ") end
    local farm = {}
    for i = 1, 9 do farm[i] = { id = 20 + i, perDay = 100 - i } end
    eq(Ids({ farm = farm }), "Farm21 Farm22 Farm23 Farm24 Farm25 Farm26")
    eq(Ids({ deals = from.deals, farm = farm }), "Buy1 Buy3 Buy4 Farm21 Farm22 Farm23")
    eq(Ids({ craft = { { id = 21, profit = 5 } }, farm = farm }), "Craft21 Farm22 Farm23 Farm24 Farm25 Farm26")
    eq(Ids({ craft = { { id = 9, profit = 5 } } }), "Craft9")
  end)
end
