-- Crafting and the "Right now" screen in the mock client. Loaded by run.lua.
return function(T)
  local test, eq, World, Start, History = T.test, T.eq, T.World, T.Start, T.History
  local NOW = 1797940800

  local function Setup(W)
    W:AddItem(110, { name = "Copper Bar", vendor = 10, class = 7, commodity = true })
    W:AddItem(111, { name = "Coarse Thread", vendor = 2, class = 7, commodity = true })
    W:AddItem(112, { name = "Copper Axe", vendor = 100, class = 2, quality = 2 })
    W:AddItem(113, { name = "Rare Dust", vendor = 0, class = 7, commodity = true })
    W:AddItem(114, { name = "Odd Trinket", vendor = 5, class = 4, quality = 2 })
    W:AddListing({ id = 110, qty = 3, price = 200 }) W:AddListing({ id = 110, qty = 50, price = 300 })
    W:AddListing({ id = 100, qty = 100, price = 100 })
    W:AddListing({ id = 112, price = 9000 })
    W:AddRecipe({ id = 1, name = "Copper Axe", makes = 112, reagents = { { 110, 5 }, { 111, 2 } } })
    W:AddRecipe({ id = 2, name = "Odd Trinket", makes = 114, reagents = { { 113, 1 } } })
    W:AddRecipe({ id = 3, name = "Enchant Boots", reagents = { { 113, 1 } } })
    W:AddRecipe({ id = 4, name = "Unknown Thing", makes = 200, reagents = { { 110, 1 } }, unlearned = true })
  end
  local function Items(ns)
    return { [112] = History(ns, 10000, { sold = 40, watched = 86400, lf = NOW - 1800 }), [114] = History(ns, 5000, { sold = 40, watched = 86400 }),
      [100] = History(ns, 1000, { sold = 400, watched = 86400, lf = NOW - 1800, qty = 100 }) }
  end
  local function Go(more)
    local W = World({ setup = Setup })
    local ns = Start(W, Items(W.ns), more)
    return W, ns
  end

  test("opening a profession remembers the recipes you know, and nothing else", function()
    local W, ns = Go()
    W:OpenProfession() W:Advance(1)
    local r = W.G.ForeverHoursDB.recipes
    assert(r[1] and r[2] and r[3] and not r[4]) eq(r[1].o, 112) eq(r[1].r[1][1], 5) eq(r[1].r[1][2], 110)
    -- another character's recipes stay theirs
    W.G.ForeverHoursDB.recipes[9] = { o = 200, n = 1, r = { { 1, 110 } }, c = { ["Somebody-Else"] = true } }
    eq(ns.MyRecipes()[9], nil)
    W:Check()
  end)

  test("the panel under the crafting window: cost, sale, profit and what's missing", function()
    local W, ns = Go()
    W.merchant = { { 111, 40, 4 }, { 113, 5, 1, 2 }, { 101, 1, 1, -1, true } }
    W:Fire("MERCHANT_SHOW")
    eq(W.G.ForeverHoursDB.vendorBuy[111], 10) eq(W.G.ForeverHoursDB.vendorBuy[113], nil, "limited stock isn't a price to count on") eq(W.G.ForeverHoursDB.vendorBuy[101], nil)
    W:OpenAH() W:Advance(1) T.Scan(W)
    W:OpenProfession() W:Advance(1) W:PickRecipe(1) W:Advance(1)
    local r = ns.JudgeRecipe(1)
    eq(r.cost, 3 * 200 + 2 * 300 + 2 * 10) eq(r.estimate, false)
    eq(r.post, 8999) eq(r.profit, r.net - r.cost) assert(r.net <= 8549)
    local page = W.G.ProfessionsFrame
    assert(T.FindText(W, page, "Costs")) assert(T.FindText(W, page, "profit"))
    W:PickRecipe(2) W:Advance(1)
    assert(T.FindText(W, page, "no price known for Rare Dust"))
    W:PickRecipe(3) W:Advance(1)
    assert(T.FindText(W, page, "doesn't make an item"))
    W:Check()
  end)

  test("Search reagents looks up what vendors don't sell, and buys nothing", function()
    local W, ns = Go()
    W.merchant = { { 111, 40, 4 } } W:Fire("MERCHANT_SHOW")
    W:OpenAH() W:Advance(1) T.Scan(W)
    W:OpenProfession() W:Advance(1) W:PickRecipe(1) W:Advance(1)
    local text = assert(T.FindText(W, W.G.ProfessionsFrame, "Search reagents"))
    W:Click(text:GetParent()) W:Advance(3)
    eq(ns.ahTab, "shop") eq(#ns.search.rows, 1) eq(ns.search.rows[1].key, 110) eq(ns.search.rows[1].entry.need, 5) eq(#(W.ah.calls or {}), 0)
    W:CloseAH() W:Advance(1)
    eq(text:GetParent():IsEnabled(), false, "needs the auction house")
    W:Check()
  end)

  test("the Crafting tab lists what pays, and says which prices are missing", function()
    local W, ns = Go()
    W.merchant = { { 111, 40, 4 } } W:Fire("MERCHANT_SHOW")
    W:OpenAH() W:Advance(1) T.Scan(W) W:OpenProfession() W:Advance(1)
    ns.Show("craft") W:Advance(2)
    local list = ns.CraftList()
    eq(#list, 2) eq(list[1].id, 112) assert(list[1].profit > 0) eq(list[2].id, 114) eq(list[2].why, "missing")
    assert(T.FindText(W, W.G.ForeverHoursFrame, "a craft")) assert(T.FindText(W, W.G.ForeverHoursFrame, "no price known for Rare Dust"))
    W:Check()
  end)

  test("the first screen says what to do right now, and why", function()
    local W, ns = Go()
    W.bags[0][1] = { id = 112, count = 1 }
    W:OpenAH() W:Advance(1) T.Scan(W) W:OpenProfession() W:Advance(1)
    ns.Show("now") W:Advance(3)
    local f = W.G.ForeverHoursFrame
    for _, verb in ipairs({ "Buy", "Sell" }) do assert(T.FindText(W, f, verb .. "  "), verb) end
    assert(T.FindText(W, f, "should resell")) assert(T.FindText(W, f, "in your bags"))
    W:Check()
    -- somebody new sees how to start instead
    local W2 = World() W2:Login(nil) W2:Advance(1) W2:Slash("") W2:Advance(1)
    assert(T.FindText(W2, W2.G.ForeverHoursFrame, "Getting started")) W2:Check()
  end)

  test("recipes and vendor prices are kept, and can't grow without limit", function()
    local W, ns = Go()
    ns.MAX_RECIPES = 2
    W:OpenProfession() W:Advance(1)
    local n = 0 for _ in pairs(W.G.ForeverHoursDB.recipes) do n = n + 1 end
    eq(n, 2)
    local db = W:Logout()
    local W2 = World({ setup = Setup }) W2:Login(db) W2:Advance(1)
    assert(next(W2.ns.MyRecipes())) W2:Check()
  end)
end
